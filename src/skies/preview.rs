//! A live preview of a sky for its setup window: the sky's shader, with the settings being tried,
//! drawn off screen with Direct3D 11 on this computer's graphics card and handed back a frame at
//! a time, so a setting can be seen before anything is applied, Roblox is closed or a whole pack
//! is compiled.
//!
//! It is the dev tools' renderer (`dev/harness/render.cpp`) in Rust. One variant of the sky is
//! drawn, the plain one Roblox uses for a game with an Atmosphere (`AdvSkyFS`, compiled through the
//! shader cache like any other), from a full-screen triangle whose vertex shader hands the pixel
//! shader the view direction Roblox's would. The constant buffers hold only what the skies read:
//! the clock, the size of a pixel, an exposure of 1, a camera position and the sun's light, set to
//! a plain afternoon; Roblox's own sky picture is a single blue texel. So the preview shows what
//! the sky's own code draws, not a game's lighting, its fog or the look.
//!
//! `start` runs it on a thread of its own and returns frames through a channel, about fifteen a
//! second, while the camera turns slowly and the clock swings as Roblox's does. Dropping the
//! receiver stops it. The COM calls go through the interfaces' vtables by position, as d3d.rs does;
//! every call's result is checked, and a failure ends the preview with its message.
//!
//! Author's note:

use anyhow::{bail, Result};
use std::ffi::c_void;
use std::ptr::null_mut;
use std::sync::mpsc::{channel, Receiver};

/// One frame of the preview, as egui wants it: width, height and RGBA bytes.
pub struct Frame {
    pub width: usize,
    pub height: usize,
    pub rgba: Vec<u8>,
    /// On the first frame only, about how long the sky takes to draw one 1080p frame on this
    /// computer's graphics card, in milliseconds; `None` on later frames and off the graphics card.
    pub cost_ms: Option<f32>,
}

/// What the preview thread sends: a frame, or why there will be none.
pub type Message = Result<Frame, String>;

const VERTEX: &str = r"
cbuffer Camera : register(b2) { float4 forward; float4 right; float4 up; float4 lens; };
struct Out { float4 position : SV_Position; float3 direction : TEXCOORD0; float2 uv : TEXCOORD1; float4 colour : TEXCOORD2; };
Out main(uint id : SV_VertexID)
{
    float2 p = float2((id << 1) & 2, id & 2);
    Out o;
    o.position = float4((p * float2(2.0, -2.0)) + float2(-1.0, 1.0), 0.0, 1.0);
    o.direction = forward.xyz + (right.xyz * (o.position.x * lens.x)) + (up.xyz * (o.position.y * lens.y));
    o.uv = p * 0.5;
    o.colour = float4(1.0, 1.0, 1.0, 1.0);
    return o;
}
";

/// Starts drawing `pixel` (a sky's pixel shader source, see `skies::preview_source`) at `width`
/// by `height`, and returns the frames as they come.
pub fn start(pixel: String, night: bool, width: u32, height: u32) -> Receiver<Message> {
    let (tx, rx) = channel();
    let spawned = std::thread::Builder::new().name("sky preview".into()).stack_size(64 * 1024 * 1024).spawn(move || {
        if let Err(e) = run(&pixel, night, width, height, |frame| tx.send(Ok(frame)).is_ok()) {
            let _ = tx.send(Err(format!("{e:#}")));
        }
    });
    if let Err(e) = spawned {
        crate::log::write(&format!("could not start the sky preview: {e}"));
    }
    rx
}

// The structures Direct3D 11 takes, laid out as d3d11.h has them.
#[repr(C)]
struct Texture2dDesc {
    width: u32,
    height: u32,
    mip_levels: u32,
    array_size: u32,
    format: u32,
    sample_count: u32,
    sample_quality: u32,
    usage: u32,
    bind_flags: u32,
    cpu_access: u32,
    misc: u32,
}

#[repr(C)]
struct SubresourceData {
    data: *const c_void,
    pitch: u32,
    slice_pitch: u32,
}

#[repr(C)]
struct BufferDesc {
    byte_width: u32,
    usage: u32,
    bind_flags: u32,
    cpu_access: u32,
    misc: u32,
    stride: u32,
}

#[repr(C)]
struct SamplerDesc {
    filter: u32,
    address: [u32; 3],
    mip_bias: f32,
    max_anisotropy: u32,
    comparison: u32,
    border: [f32; 4],
    min_lod: f32,
    max_lod: f32,
}

#[repr(C)]
struct Viewport {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    min_depth: f32,
    max_depth: f32,
}

#[repr(C)]
struct Mapped {
    data: *mut u8,
    row_pitch: u32,
    depth_pitch: u32,
}

const R8G8B8A8_UNORM: u32 = 28;
const USAGE_DEFAULT: u32 = 0;
const USAGE_IMMUTABLE: u32 = 1;
const USAGE_STAGING: u32 = 3;
const BIND_CONSTANT_BUFFER: u32 = 0x4;
const BIND_SHADER_RESOURCE: u32 = 0x8;
const BIND_RENDER_TARGET: u32 = 0x20;
const CPU_ACCESS_READ: u32 = 0x2_0000;
const FILTER_LINEAR: u32 = 0x15;
const ADDRESS_CLAMP: u32 = 3;
const TRIANGLE_LIST: u32 = 4;
const MAP_READ: u32 = 1;

/// A COM interface pointer, released when dropped.
struct Com(*mut c_void);

impl Com {
    /// The interface's method at `index` in its vtable.
    unsafe fn method<F: Copy>(&self, index: usize) -> F {
        let vtable = *(self.0 as *const *const usize);
        std::mem::transmute_copy(&*vtable.add(index))
    }
}

impl Drop for Com {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe {
                let release: unsafe extern "system" fn(*mut c_void) -> u32 = self.method(2);
                release(self.0);
            }
        }
    }
}

fn check(hr: i32, what: &str) -> Result<()> {
    if hr < 0 {
        bail!("{what} failed (0x{:08x})", hr as u32);
    }
    Ok(())
}

/// Draws frames until `send` says no one is looking any more.
fn run(pixel: &str, night: bool, width: u32, height: u32, mut send: impl FnMut(Frame) -> bool) -> Result<()> {
    let vertex_code = super::d3d::compile(VERTEX, "main", "vs_5_0")?;
    let pixel_code = super::pack::compiled("sky preview", pixel, "ps_5_0")?;
    unsafe {
        type CreateDevice =
            unsafe extern "system" fn(*mut c_void, u32, *mut c_void, u32, *const u32, u32, u32, *mut *mut c_void, *mut u32, *mut *mut c_void) -> i32;
        let lib = libloading::Library::new("d3d11.dll")?;
        let create: libloading::Symbol<CreateDevice> = lib.get(b"D3D11CreateDevice\0")?;
        let (mut device, mut context) = (null_mut(), null_mut());
        // The graphics card, or Windows' software device where there is none. Timing means nothing
        // on the software device, so it is only measured on the graphics card (driver 1).
        let mut hardware = false;
        for driver in [1, 5] {
            if create(null_mut(), driver, null_mut(), 0, std::ptr::null(), 0, 7, &mut device, null_mut(), &mut context) >= 0 {
                hardware = driver == 1;
                break;
            }
        }
        if device.is_null() {
            bail!("Direct3D 11 is not available");
        }
        let (device, context) = (Com(device), Com(context));

        // ID3D11Device methods, by their place in its vtable.
        type Create<D> = unsafe extern "system" fn(*mut c_void, *const D, *const SubresourceData, *mut *mut c_void) -> i32;
        type CreateView = unsafe extern "system" fn(*mut c_void, *mut c_void, *const c_void, *mut *mut c_void) -> i32;
        type CreateShader = unsafe extern "system" fn(*mut c_void, *const u8, usize, *mut c_void, *mut *mut c_void) -> i32;
        type CreateSampler = unsafe extern "system" fn(*mut c_void, *const SamplerDesc, *mut *mut c_void) -> i32;
        let create_buffer: Create<BufferDesc> = device.method(3);
        let create_texture: Create<Texture2dDesc> = device.method(5);
        let create_resource_view: CreateView = device.method(7);
        let create_target_view: CreateView = device.method(9);
        let create_vertex: CreateShader = device.method(12);
        let create_pixel: CreateShader = device.method(15);
        let create_sampler: CreateSampler = device.method(23);

        let mut out = null_mut();
        check(create_vertex(device.0, vertex_code.as_ptr(), vertex_code.len(), null_mut(), &mut out), "creating the vertex shader")?;
        let vertex = Com(out);
        check(create_pixel(device.0, pixel_code.as_ptr(), pixel_code.len(), null_mut(), &mut out), "creating the sky's shader")?;
        let pixel = Com(out);

        let mut desc = Texture2dDesc {
            width,
            height,
            mip_levels: 1,
            array_size: 1,
            format: R8G8B8A8_UNORM,
            sample_count: 1,
            sample_quality: 0,
            usage: USAGE_DEFAULT,
            bind_flags: BIND_RENDER_TARGET,
            cpu_access: 0,
            misc: 0,
        };
        check(create_texture(device.0, &desc, std::ptr::null(), &mut out), "creating the picture")?;
        let target = Com(out);
        check(create_target_view(device.0, target.0, std::ptr::null(), &mut out), "creating the picture's view")?;
        let view = Com(out);
        (desc.usage, desc.bind_flags, desc.cpu_access) = (USAGE_STAGING, 0, CPU_ACCESS_READ);
        check(create_texture(device.0, &desc, std::ptr::null(), &mut out), "creating the copy to read")?;
        let staging = Com(out);

        // Roblox's own sky picture: one mid-blue texel, so the shader has something to read.
        let texel: [u8; 4] = [64, 102, 166, 255];
        let one = Texture2dDesc { width: 1, height: 1, usage: USAGE_IMMUTABLE, bind_flags: BIND_SHADER_RESOURCE, ..desc };
        let init = SubresourceData { data: texel.as_ptr().cast(), pitch: 4, slice_pitch: 4 };
        check(create_texture(device.0, &Texture2dDesc { cpu_access: 0, ..one }, &init, &mut out), "creating the sky picture")?;
        let sky = Com(out);
        check(create_resource_view(device.0, sky.0, std::ptr::null(), &mut out), "creating the sky picture's view")?;
        let sky_view = Com(out);
        let sampler_desc = SamplerDesc {
            filter: FILTER_LINEAR,
            address: [ADDRESS_CLAMP; 3],
            mip_bias: 0.0,
            max_anisotropy: 1,
            comparison: 0,
            border: [0.0; 4],
            min_lod: 0.0,
            max_lod: f32::MAX,
        };
        check(create_sampler(device.0, &sampler_desc, &mut out), "creating the sampler")?;
        let sampler = Com(out);

        // The globals: a camera position (where lightning strikes), the fog colour slot's 1s, an
        // exposure of 1, a pixel's size, and an afternoon sun so skies that follow it have one.
        let mut globals = [0f32; 61 * 4];
        globals[11 * 4] = 120.0;
        globals[(11 * 4) + 2] = -340.0;
        // A night sky is shown by night: a dim light from below the horizon.
        let (light, way) = if night { ([0.12, 0.14, 0.2], [-0.4, 0.6, -0.7]) } else { ([1.0, 0.95, 0.85], [-0.4, -0.6, -0.7]) };
        globals[15 * 4..15 * 4 + 3].copy_from_slice(&light);
        globals[16 * 4..16 * 4 + 3].copy_from_slice(&way);
        globals[19 * 4..19 * 4 + 3].copy_from_slice(&[1.0, 1.0, 1.0]);
        globals[(20 * 4) + 1] = 1.0;
        globals[50 * 4] = 1.0 / width as f32;
        globals[(50 * 4) + 1] = 1.0 / height as f32;
        // The sky's own picture shows everywhere.
        let mut params = [0f32; 22 * 4];
        params[(14 * 4) + 1] = 1.0;
        let buffer = |bytes: u32, data: Option<*const c_void>| -> Result<Com> {
            let desc = BufferDesc { byte_width: bytes, usage: USAGE_DEFAULT, bind_flags: BIND_CONSTANT_BUFFER, cpu_access: 0, misc: 0, stride: 0 };
            let init = data.map(|data| SubresourceData { data, pitch: 0, slice_pitch: 0 });
            let mut out = null_mut();
            check(create_buffer(device.0, &desc, init.as_ref().map_or(std::ptr::null(), |i| i as *const _), &mut out), "creating a constant buffer")?;
            Ok(Com(out))
        };
        let cb0 = buffer(61 * 16, None)?;
        let cb1 = buffer(22 * 16, Some(params.as_ptr().cast()))?;
        let cb2 = buffer(64, None)?;

        // ID3D11DeviceContext methods, by their place in its vtable.
        type SetBuffers = unsafe extern "system" fn(*mut c_void, u32, u32, *const *mut c_void);
        type SetShader = unsafe extern "system" fn(*mut c_void, *mut c_void, *const *mut c_void, u32);
        let vs_set_buffers: SetBuffers = context.method(7);
        let ps_set_resources: SetBuffers = context.method(8);
        let ps_set_shader: SetShader = context.method(9);
        let ps_set_samplers: SetBuffers = context.method(10);
        let vs_set_shader: SetShader = context.method(11);
        let draw: unsafe extern "system" fn(*mut c_void, u32, u32) = context.method(13);
        let map: unsafe extern "system" fn(*mut c_void, *mut c_void, u32, u32, u32, *mut Mapped) -> i32 = context.method(14);
        let unmap: unsafe extern "system" fn(*mut c_void, *mut c_void, u32) = context.method(15);
        let ps_set_buffers: SetBuffers = context.method(16);
        let set_topology: unsafe extern "system" fn(*mut c_void, u32) = context.method(24);
        let set_targets: unsafe extern "system" fn(*mut c_void, u32, *const *mut c_void, *mut c_void) = context.method(33);
        let set_viewports: unsafe extern "system" fn(*mut c_void, u32, *const Viewport) = context.method(44);
        let copy: unsafe extern "system" fn(*mut c_void, *mut c_void, *mut c_void) = context.method(47);
        let update: unsafe extern "system" fn(*mut c_void, *mut c_void, u32, *const c_void, *const c_void, u32, u32) = context.method(48);
        let clear: unsafe extern "system" fn(*mut c_void, *mut c_void, *const [f32; 4]) = context.method(50);

        let viewport = Viewport { x: 0.0, y: 0.0, width: width as f32, height: height as f32, min_depth: 0.0, max_depth: 1.0 };
        set_viewports(context.0, 1, &viewport);
        set_targets(context.0, 1, &view.0, null_mut());
        set_topology(context.0, TRIANGLE_LIST);
        vs_set_shader(context.0, vertex.0, std::ptr::null(), 0);
        ps_set_shader(context.0, pixel.0, std::ptr::null(), 0);
        ps_set_buffers(context.0, 0, 2, [cb0.0, cb1.0].as_ptr());
        vs_set_buffers(context.0, 2, 1, &cb2.0);
        ps_set_resources(context.0, 0, 1, &sky_view.0);
        ps_set_samplers(context.0, 0, 1, &sampler.0);

        // About how long one 1080p frame takes on the graphics card: many draws are queued to a
        // 1080p target and the GPU is made to finish them all at once (the final read blocks until
        // it has), so the wall-clock over them, less a warm-up, is close to the GPU's own time per
        // frame. Only a rough figure, to tell a light sky from a heavy one.
        let cost_ms = (|| {
            if !hardware {
                return None;
            }
            let big = Texture2dDesc { width: 1920, height: 1080, ..Texture2dDesc { width, height, ..desc } };
            let mut t = null_mut();
            if create_texture(
                device.0,
                &Texture2dDesc { usage: USAGE_DEFAULT, bind_flags: BIND_RENDER_TARGET, cpu_access: 0, ..big },
                std::ptr::null(),
                &mut t,
            ) < 0
            {
                return None;
            }
            let big_target = Com(t);
            if create_target_view(device.0, big_target.0, std::ptr::null(), &mut t) < 0 {
                return None;
            }
            let big_view = Com(t);
            let mut st = null_mut();
            if create_texture(
                device.0,
                &Texture2dDesc { usage: USAGE_STAGING, bind_flags: 0, cpu_access: CPU_ACCESS_READ, ..big },
                std::ptr::null(),
                &mut st,
            ) < 0
            {
                return None;
            }
            let big_staging = Com(st);
            globals[(19 * 4) + 3] = 0.5;
            update(context.0, cb0.0, 0, std::ptr::null(), globals.as_ptr().cast(), 0, 0);
            let big_vp = Viewport { x: 0.0, y: 0.0, width: 1920.0, height: 1080.0, min_depth: 0.0, max_depth: 1.0 };
            set_viewports(context.0, 1, &big_vp);
            set_targets(context.0, 1, &big_view.0, null_mut());
            // The time to finish a batch of draws, forced to complete by a read of the last.
            let batch = |n: u32| {
                for _ in 0..n {
                    clear(context.0, big_view.0, &[0.0, 0.0, 0.0, 1.0]);
                    draw(context.0, 3, 0);
                }
                copy(context.0, big_staging.0, big_target.0);
                let mut m = Mapped { data: null_mut(), row_pitch: 0, depth_pitch: 0 };
                if map(context.0, big_staging.0, 0, MAP_READ, 0, &mut m) >= 0 {
                    unmap(context.0, big_staging.0, 0);
                }
            };
            batch(8); // warm up: the first use of a shader is slower
            const N: u32 = 60;
            let start = std::time::Instant::now();
            batch(N);
            let per_frame = start.elapsed().as_secs_f32() * 1000.0 / N as f32;
            // Put the preview's own target and viewport back for the display loop.
            set_viewports(context.0, 1, &viewport);
            set_targets(context.0, 1, &view.0, null_mut());
            Some(per_frame)
        })();

        let started = std::time::Instant::now();
        let mut first = true;
        loop {
            let t = started.elapsed().as_secs_f32();
            // Roblox's clock swings from 0 to 1 and back; the preview's takes 20 seconds each way.
            globals[(19 * 4) + 3] = 1.0 - ((t / 20.0) % 2.0 - 1.0).abs();
            update(context.0, cb0.0, 0, std::ptr::null(), globals.as_ptr().cast(), 0, 0);
            update(context.0, cb2.0, 0, std::ptr::null(), camera(t, width, height).as_ptr().cast(), 0, 0);
            clear(context.0, view.0, &[0.0, 0.0, 0.0, 1.0]);
            draw(context.0, 3, 0);
            copy(context.0, staging.0, target.0);
            let mut mapped = Mapped { data: null_mut(), row_pitch: 0, depth_pitch: 0 };
            check(map(context.0, staging.0, 0, MAP_READ, 0, &mut mapped), "reading the picture")?;
            let row = width as usize * 4;
            let mut rgba = Vec::with_capacity(row * height as usize);
            for y in 0..height as usize {
                rgba.extend_from_slice(std::slice::from_raw_parts(mapped.data.add(y * mapped.row_pitch as usize), row));
            }
            unmap(context.0, staging.0, 0);
            // The shader writes the sky's alpha too; the preview shows it opaque.
            for pixel in rgba.as_chunks_mut::<4>().0 {
                pixel[3] = 255;
            }
            let cost = first.then_some(cost_ms).flatten();
            first = false;
            if !send(Frame { width: width as usize, height: height as usize, rgba, cost_ms: cost }) {
                return Ok(());
            }
            std::thread::sleep(std::time::Duration::from_millis(66));
        }
    }
}

/// The camera at `t` seconds: looking a little above the horizon, turning once a minute.
fn camera(t: f32, width: u32, height: u32) -> [f32; 16] {
    let (pitch, yaw) = (12f32.to_radians(), t * std::f32::consts::TAU / 60.0);
    let forward = [pitch.cos() * yaw.cos(), pitch.sin(), pitch.cos() * yaw.sin()];
    let right = [-yaw.sin(), 0.0, yaw.cos()];
    // up = right x forward
    let up = [
        (right[1] * forward[2]) - (right[2] * forward[1]),
        (right[2] * forward[0]) - (right[0] * forward[2]),
        (right[0] * forward[1]) - (right[1] * forward[0]),
    ];
    let half = (35f32).to_radians().tan();
    let mut out = [0f32; 16];
    out[..3].copy_from_slice(&forward);
    out[4..7].copy_from_slice(&right);
    out[8..11].copy_from_slice(&up);
    out[12] = half * width as f32 / height as f32;
    out[13] = half;
    out
}

#[cfg(test)]
mod tests {
    /// The preview draws a sky: the first frame of Synthwave comes back the size asked for, and
    /// not all one colour.
    #[test]
    fn a_sky_preview_draws() {
        let (source, night) = super::super::preview_source(super::super::Effect::Synthwave, None, &Default::default()).unwrap();
        let rx = super::start(source, night, 160, 90);
        let frame = rx.recv_timeout(std::time::Duration::from_secs(120)).expect("a frame").expect("no error");
        assert_eq!((frame.width, frame.height, frame.rgba.len()), (160, 90, 160 * 90 * 4));
        // RBXCACHE_SAVE_PREVIEW=<file.png> keeps the frame, to look at.
        if let Some(path) = std::env::var_os("RBXCACHE_SAVE_PREVIEW") {
            image::RgbaImage::from_raw(160, 90, frame.rgba.clone()).unwrap().save(path).unwrap();
        }
        let first = &frame.rgba[..4];
        assert!(frame.rgba.as_chunks::<4>().0.iter().any(|p| p[..] != *first), "the picture is all one colour");
    }
}
