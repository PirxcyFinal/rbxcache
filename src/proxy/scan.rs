//! Read the Windows player's OpenSSL connection secrets. Only ever reads.
//!
//! The player keeps each live connection in private memory. A lookup searches for the TLS
//! client random from the handshake, then checks the bytes around it rederive as that
//! connection. The last place a connection was found is tried first, so the next request
//! does not walk the whole process again.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

use super::layout::{self, Secrets};

#[cfg(windows)]
pub fn lookup(random: &[u8; 32], stop: &AtomicBool) -> Option<Secrets> {
    let pid = find_pid()?;
    let process = Process::open(pid)?;
    let module = process.module()?;
    if let Some(found) = near(&process, pid, random, &module, stop) {
        return Some(found);
    }
    for region in process.regions() {
        if stop.load(Ordering::Relaxed) {
            return None;
        }
        if let Some(found) = region_search(&process, pid, &region, random, &module, stop) {
            return Some(found);
        }
    }
    None
}

#[cfg(not(windows))]
pub fn lookup(_random: &[u8; 32], _stop: &AtomicBool) -> Option<Secrets> {
    None
}

#[cfg(windows)]
fn near(process: &Process, pid: u32, random: &[u8; 32], module: &std::ops::Range<u64>, stop: &AtomicBool) -> Option<Secrets> {
    let hint = (*HINT.lock().ok()?)?;
    if hint.0 != pid {
        return None;
    }
    let start = hint.1.saturating_sub(256 * 1024);
    region_search(process, pid, &Mem { start, size: 512 * 1024 }, random, module, stop)
}

#[cfg(windows)]
struct Mem {
    start: u64,
    size: u64,
}

#[cfg(windows)]
fn region_search(process: &Process, pid: u32, region: &Mem, random: &[u8; 32], module: &std::ops::Range<u64>, stop: &AtomicBool) -> Option<Secrets> {
    let finder = memchr::memmem::Finder::new(random);
    let mut offset = 0u64;
    while offset < region.size {
        if stop.load(Ordering::Relaxed) {
            return None;
        }
        let address = region.start + offset;
        let length = (4 * 1024 * 1024 + 31).min(region.size - offset) as usize;
        let mut buf = vec![0u8; length];
        let read = process.read(address, &mut buf);
        for at in finder.find_iter(&buf[..read]) {
            let Some(base) = (address + at as u64).checked_sub(layout::CLIENT_RANDOM_OFFSET) else { continue };
            let mut raw = vec![0u8; layout::STRUCT_SIZE.max(0x908)];
            if process.read(base, &mut raw) < layout::STRUCT_SIZE {
                continue;
            }
            let read_at = |addr: u64, into: &mut [u8]| process.read(addr, into) == into.len();
            if let Some(secrets) = layout::validate(&raw, &read_at, module.clone()) {
                if let Ok(mut hint) = HINT.lock() {
                    *hint = Some((pid, base));
                }
                let found_random = raw.get(layout::CLIENT_RANDOM_OFFSET as usize..layout::CLIENT_RANDOM_OFFSET as usize + 32);
                if found_random == Some(random.as_slice()) {
                    return Some(secrets);
                }
            }
        }
        offset += 4 * 1024 * 1024;
    }
    None
}

#[cfg(windows)]
static HINT: Mutex<Option<(u32, u64)>> = Mutex::new(None);

#[cfg(windows)]
struct Process {
    handle: windows_sys::Win32::Foundation::HANDLE,
}

#[cfg(windows)]
impl Process {
    fn open(pid: u32) -> Option<Self> {
        use windows_sys::Win32::System::Threading::{OpenProcess, PROCESS_QUERY_INFORMATION, PROCESS_VM_READ};
        let handle = unsafe { OpenProcess(PROCESS_QUERY_INFORMATION | PROCESS_VM_READ, 0, pid) };
        if handle.is_null() {
            None
        } else {
            Some(Self { handle })
        }
    }

    fn read(&self, address: u64, buffer: &mut [u8]) -> usize {
        let mut read = 0usize;
        let status =
            unsafe { NtReadVirtualMemory(self.handle, address as *const std::ffi::c_void, buffer.as_mut_ptr().cast(), buffer.len(), &mut read) };
        if status == 0 {
            read.min(buffer.len())
        } else {
            0
        }
    }

    fn module(&self) -> Option<std::ops::Range<u64>> {
        use std::mem::size_of;
        use windows_sys::Win32::System::ProcessStatus::{EnumProcessModulesEx, GetModuleInformation, LIST_MODULES_ALL, MODULEINFO};
        let mut modules = [std::ptr::null_mut(); 256];
        let mut needed = 0u32;
        let mut info = MODULEINFO { lpBaseOfDll: std::ptr::null_mut(), SizeOfImage: 0, EntryPoint: std::ptr::null_mut() };
        let ok = unsafe {
            EnumProcessModulesEx(self.handle, modules.as_mut_ptr(), std::mem::size_of_val(&modules) as u32, &mut needed, LIST_MODULES_ALL) != 0
                && GetModuleInformation(self.handle, modules[0], &mut info, size_of::<MODULEINFO>() as u32) != 0
        };
        let start = info.lpBaseOfDll as u64;
        if !ok || start == 0 {
            None
        } else {
            Some(start..start + u64::from(info.SizeOfImage))
        }
    }

    fn regions(&self) -> Vec<Mem> {
        use std::mem::{size_of, zeroed};
        use windows_sys::Win32::System::Memory::{VirtualQueryEx, MEMORY_BASIC_INFORMATION, MEM_COMMIT, MEM_PRIVATE, PAGE_GUARD, PAGE_NOACCESS};
        const READABLE: [u32; 5] = [0x02, 0x04, 0x20, 0x40, 0x80];
        let mut regions = Vec::new();
        let mut address = 0usize;
        loop {
            let mut info: MEMORY_BASIC_INFORMATION = unsafe { zeroed() };
            let written = unsafe { VirtualQueryEx(self.handle, address as *const _, &mut info, size_of::<MEMORY_BASIC_INFORMATION>()) };
            if written == 0 {
                break;
            }
            let start = info.BaseAddress as usize;
            let next = start.saturating_add(info.RegionSize);
            if next <= address {
                break;
            }
            address = next;
            if info.State == MEM_COMMIT
                && info.Type == MEM_PRIVATE
                && info.Protect & (PAGE_GUARD | PAGE_NOACCESS) == 0
                && READABLE.contains(&(info.Protect & 0xff))
            {
                regions.push(Mem { start: start as u64, size: info.RegionSize as u64 });
            }
        }
        regions
    }
}

#[cfg(windows)]
impl Drop for Process {
    fn drop(&mut self) {
        unsafe { windows_sys::Win32::Foundation::CloseHandle(self.handle) };
    }
}

#[cfg(windows)]
fn find_pid() -> Option<u32> {
    use std::mem::{size_of, zeroed};
    use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W, TH32CS_SNAPPROCESS,
    };
    use windows_sys::Win32::System::ProcessStatus::{GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
    let snapshot = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) };
    if snapshot.is_null() || snapshot == INVALID_HANDLE_VALUE {
        return None;
    }
    let mut entry: PROCESSENTRY32W = unsafe { zeroed() };
    entry.dwSize = size_of::<PROCESSENTRY32W>() as u32;
    let mut pids = Vec::new();
    let mut more = unsafe { Process32FirstW(snapshot, &mut entry) } != 0;
    while more {
        let end = entry.szExeFile.iter().position(|&c| c == 0).unwrap_or(entry.szExeFile.len());
        let name = String::from_utf16_lossy(&entry.szExeFile[..end]);
        if name.eq_ignore_ascii_case("RobloxPlayerBeta.exe") {
            pids.push(entry.th32ProcessID);
        }
        more = unsafe { Process32NextW(snapshot, &mut entry) } != 0;
    }
    unsafe { CloseHandle(snapshot) };
    let working = |pid| {
        let process = Process::open(pid)?;
        let mut counters: PROCESS_MEMORY_COUNTERS = unsafe { zeroed() };
        counters.cb = size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
        let ok = unsafe { GetProcessMemoryInfo(process.handle, &mut counters, counters.cb) };
        Some(if ok != 0 { counters.WorkingSetSize } else { 0 })
    };
    pids.into_iter().max_by_key(|pid| working(*pid).unwrap_or(0))
}

#[cfg(windows)]
#[link(name = "ntdll")]
extern "system" {
    fn NtReadVirtualMemory(
        process: windows_sys::Win32::Foundation::HANDLE,
        address: *const std::ffi::c_void,
        buffer: *mut std::ffi::c_void,
        size: usize,
        read: *mut usize,
    ) -> i32;
}
