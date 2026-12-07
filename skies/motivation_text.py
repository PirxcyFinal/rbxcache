# Builds src/skies/hlsl/motivation_text.hlsl: the Motivation sky's lines and the letters they are
# written in, as tables packed into the shader.
#   python motivation_text.py <repo> [check.png]
# The letters are Barlow Condensed ExtraBold (SIL Open Font License), the app's own font, from
# assets/. Capitals only, with a little punctuation.
#
# Each letter's signed distance to its outline (negative inside, in em units, clamped to +-RANGE,
# kept as 4 bits) is sampled on a grid of COLS x ROWS points STEP em apart, from LEFT across and
# TOP down, with the letter's origin on the baseline at (0, 0). 32 values fill a uint4, so one
# row of a letter is one uint4. Each line is wrapped here into one to three rows of text, and each
# row's width is worked out from the font's advances, so the shader can centre it.
#
# The lines are the project's own or old proverbs and sayings long out of copyright; nothing is
# quoted from a living author, a film or a song.
import os
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import distance_transform_edt, map_coordinates

COLS, ROWS, STEP, LEFT, TOP, RANGE = 32, 36, 0.0275, -0.08, 0.80, 0.08
TRACKING = 0.03          # em added to every advance: capitals read better a little apart
EM, MARGIN = 400, 80
CHARSET = " ABCDEFGHIJKLMNOPQRSTUVWXYZ.,!?'-:"
WIDEST = 11.0            # em; a line wider than this is split over more rows

LINES = """
One more round.
Breathe. Aim. Win.
Every loss is a lesson.
Stay calm under fire.
Play your own game.
Reset. Refocus. Go again.
Trust your aim.
Clutch moments are made in practice.
Win the next fight.
Forget the last round.
Good teams talk.
Hold the line.
Patience wins duels.
Slow is smooth, smooth is fast.
Your best round is still ahead.
Warm up, then show up.
Don't tilt. Adapt.
Learn the map, own the map.
Every pro was once a beginner.
Losing streaks end.
The comeback starts now.
Respect every opponent.
Play to improve, not to impress.
Fall down, respawn, go again.
Small wins add up.
Focus on what you control.
Calm hands, clear head.
Be the teammate you want.
One fight at a time.
Confidence is built, not born.
Make them earn it.
Today is a good day to win.
Rank is a number. Skill is a journey.
Stay hungry, stay humble.
Hard work beats luck.
Mistakes mean you're trying.
Progress, not perfection.
Keep going. You're closer than you think.
You've survived every bad day so far.
Be proud of how far you've come.
Dream big. Start small. Act now.
Done is better than perfect.
Courage is fear that keeps going.
Believe you can and you're halfway there.
Small steps every day.
Discipline is choosing what you want most.
Rest if you must, but don't quit.
The only way out is through.
Fortune favours the bold.
Well begun is half done.
A journey of a thousand miles begins with a single step.
Fall seven times, stand up eight.
The best time to start was yesterday. The next best is now.
Stars can't shine without darkness.
What we think, we become.
Act as if what you do makes a difference. It does.
Do what you can, with what you have, where you are.
Luck is what happens when preparation meets opportunity.
Difficulties strengthen the mind, as labour does the body.
It does not matter how slowly you go, as long as you do not stop.
Our greatest glory is in rising every time we fall.
The harder the conflict, the greater the triumph.
Energy and persistence conquer all things.
Well done is better than well said.
What stands in the way becomes the way.
You have power over your mind, not outside events.
We suffer more in imagination than in reality.
Life is long if you know how to use it.
Begin at once to live.
The secret of getting ahead is getting started.
Little by little, one travels far.
Today's struggle is tomorrow's strength.
Your only limit is you.
Push yourself. No one else will do it for you.
Great things never came from comfort zones.
Don't stop when you're tired. Stop when you're done.
Wake up with determination.
Go to bed with satisfaction.
Doubt kills more dreams than failure ever will.
Be stronger than your excuses.
Make today count.
Win the morning, win the day.
Chase the feeling of getting better.
Stay patient and trust your journey.
Good things take time.
Bet on yourself.
Prove them wrong.
Pressure makes diamonds.
The game isn't over until you stop playing.
Defeat is a teacher, not an ending.
Believe in the you that hasn't happened yet.
Keep showing up.
The only bad game is one you learn nothing from.
Train hard, play easy.
Silence the doubt with action.
Focus. Commit. Execute.
Earn your wins.
Own the moment.
Leave it all on the map.
Never settle.
Stay sharp.
Strong minds win long games.
Stay in the fight.
Head up. Next round.
Shake it off and lock in.
Lock in.
Trust the process.
Bad round? Good comeback.
Find a way.
Big plays start with small choices.
Your future self is watching.
Be kind. Play fair. Win anyway.
Celebrate the small wins.
Kindness is a strength.
GG means something. Mean it.
Every day is a fresh start.
You are capable of amazing things.
Light comes after the darkest hour.
Keep moving forward.
Grow through what you go through.
Be the energy you want to find.
You were made for this.
Hard roads lead to beautiful places.
Mindset is everything.
Shoot your shot.
No pressure, no diamonds.
One step closer every day.
Effort is never wasted.
Patience is power.
You can do hard things.
Choose progress over pride.
Every rep counts.
The best view comes after the hardest climb.
Aim high.
Stay focused, stay humble.
Do it for the future you.
Fear is a reaction. Courage is a decision.
Do something today your future self will thank you for.
Failure is part of success.
Respawn stronger.
There is no lift to the top. Take the stairs.
Speak less, play more.
Find joy in the grind.
Eyes up. Crosshair ready.
Think fast, stay calm.
Peek with purpose.
Win or learn.
Today, try one new thing.
Your effort is your power.
Make it happen.
Stay the course.
Be brave enough to be bad at something new.
Sunrise means another chance.
New day, new wins.
Breathe in confidence, breathe out doubt.
You belong in this lobby.
Keep calm and carry on.
Where there's a will, there's a way.
Practice makes progress.
Rome wasn't built in a day.
Actions speak louder than words.
Every cloud has a silver lining.
When the going gets tough, the tough get going.
Slow and steady wins the race.
Strike while the iron is hot.
The early bird catches the worm.
Tomorrow is another day.
Hope for the best, prepare for the worst.
Good things come to those who work.
Winners were once losers who kept going.
Nobody is born a champion.
The scoreboard resets. So can you.
Talk less, aim more.
Clear mind, steady hands.
Never fear the rematch.
Learn from every death.
Every round is a new chance.
Ready, set, go.
Let your play do the talking.
Keep your cool.
The harder you work, the luckier you get.
Make the most of every moment.
Your pace, your race.
Smile. You're still in it.
Go one better than yesterday.
Practice in silence. Let the wins be loud.
Comfort is the enemy of growth.
Stay curious, keep learning.
The wins will come.
It's never too late to turn it around.
Believe in your team.
One good round changes everything.
Show up for yourself.
Be patient with yourself.
Every master started somewhere.
Keep it simple.
Stay positive, play hard.
Better every day.
You've got this.
""".strip().splitlines()

repo = sys.argv[1]
font = ImageFont.truetype(os.path.join(repo, 'assets', 'BarlowCondensed-ExtraBold.ttf'), EM)
advance = {c: font.getlength(c) / EM + TRACKING for c in CHARSET}


def width(text):
    return sum(advance[c] for c in text) - TRACKING


def wrap(text):
    """Splits a line into the fewest rows no wider than WIDEST, as even as the words allow."""
    words = text.split(' ')
    for rows in (1, 2, 3):
        best = None
        # Every way of cutting the words into `rows` runs.
        def cuts(start, left):
            if left == 1:
                yield [' '.join(words[start:])]
                return
            for end in range(start + 1, len(words) - left + 2):
                for rest in cuts(end, left - 1):
                    yield [' '.join(words[start:end])] + rest
        if len(words) < rows:
            continue
        for split in cuts(0, rows):
            widest = max(width(r) for r in split)
            if widest <= WIDEST and (best is None or widest < best[0]):
                best = (widest, split)
        if best:
            return best[1]
    raise SystemExit(f'too long for three rows: {text}')


lines = [line.strip().upper() for line in LINES if line.strip()]
assert len(set(lines)) == len(lines), 'a line is there twice'
for line in lines:
    bad = set(line) - set(CHARSET)
    assert not bad, f'{line}: no letter for {bad}'

# The letters, drawn large; each one's signed distance sampled on the grid.
canvas_w, canvas_h = int(EM * 1.2) + 2 * MARGIN, int(EM * 1.2) + 2 * MARGIN
base_x, base_y = MARGIN + int(EM * 0.1), MARGIN + int(EM * 0.9)
glyphs = []
for c in CHARSET[1:]:
    img = Image.new('L', (canvas_w, canvas_h), 0)
    ImageDraw.Draw(img).text((base_x, base_y), c, font=font, fill=255, anchor='ls')
    inside = np.asarray(img) > 127
    ys, xs = np.nonzero(inside)
    left, right = (xs.min() - base_x) / EM, (xs.max() - base_x) / EM
    top, bottom = (base_y - ys.min()) / EM, (base_y - ys.max()) / EM
    assert left - RANGE >= LEFT - STEP and right + RANGE <= LEFT + COLS * STEP + STEP, f'{c} is too wide for the grid'
    assert top + RANGE <= TOP + STEP and bottom - RANGE >= TOP - ROWS * STEP - STEP, f'{c} is too tall for the grid'
    sdf = (distance_transform_edt(~inside) - distance_transform_edt(inside)) / EM
    gy, gx = np.meshgrid(TOP - (np.arange(ROWS) + 0.5) * STEP, LEFT + (np.arange(COLS) + 0.5) * STEP, indexing='ij')
    grid = map_coordinates(sdf, [(base_y - gy * EM).ravel(), (base_x + gx * EM).ravel()], order=1).reshape(ROWS, COLS)
    glyphs.append(np.round((np.clip(grid, -RANGE, RANGE) / RANGE * 0.5 + 0.5) * 15).astype(np.uint32))

rows_out = []
for g in glyphs:
    for row in g:
        words = [int(sum(int(row[8 * j + k]) << (4 * k) for k in range(8))) for j in range(4)]
        rows_out.append(words)

# The text, six bits a character, five to a uint and twenty to a uint4; each line's rows as
# start (14 bits), length (5 bits) and width in 32nds of an em (10 bits).
chars, quotes = [], []
for line in lines:
    parts = []
    for row in wrap(line):
        assert len(row) < 32
        parts.append(len(chars) | (len(row) << 14) | (int(round(width(row) * 32)) << 19))
        chars += [CHARSET.index(c) for c in row]
    quotes.append(parts + [0] * (3 - len(parts)) + [len(parts)])
assert len(chars) < (1 << 14)
while len(chars) % 20:
    chars.append(0)
packed = []
for i in range(0, len(chars), 20):
    packed.append([sum(chars[i + 5 * j + k] << (6 * k) for k in range(5)) for j in range(4)])
adv = [advance[c] for c in CHARSET]
while len(adv) % 4:
    adv.append(0.0)

entries = len(rows_out) + len(packed) + len(quotes) + len(adv) // 4
assert entries < 4096, f'{entries} table entries; Direct3D allows 4096'


def uint4s(rows, per_line):
    out = []
    for r in rows:
        out.append('uint4(' + ', '.join(f'0x{v:08x}' for v in r) + ')')
    return ',\n'.join('    ' + ', '.join(out[i:i + per_line]) for i in range(0, len(out), per_line))


out = os.path.join(repo, 'src', 'skies', 'hlsl', 'motivation_text.hlsl')
with open(out, 'w', encoding='utf-8', newline='\n') as f:
    f.write('// Generated by skies/motivation_text.py from Barlow Condensed ExtraBold (SIL Open Font License).\n')
    f.write('// Do not edit by hand; change the lines there and run it again.\n\n')
    f.write(f'static const uint TEXT_COLS = {COLS};\nstatic const uint TEXT_ROWS = {ROWS};\n')
    f.write(f'static const float TEXT_STEP = {STEP};\nstatic const float TEXT_LEFT = {LEFT};\nstatic const float TEXT_TOP = {TOP};\n')
    f.write(f'static const float TEXT_RANGE = {RANGE};\nstatic const uint QUOTE_COUNT = {len(quotes)};\n\n')
    f.write(f'// Each character\'s advance in em, by its code ({CHARSET!r}, from 0).\n')
    f.write(f'static const float4 TEXT_ADVANCE[{len(adv) // 4}] = {{\n')
    f.write(',\n'.join('    float4(' + ', '.join(f'{v:.4f}' for v in adv[i:i + 4]) + ')' for i in range(0, len(adv), 4)))
    f.write('\n};\n\n')
    f.write(f'// Each letter (code - 1), {ROWS} rows from the top, 8 four-bit distances to a uint.\n')
    f.write(f'static const uint4 TEXT_GLYPHS[{len(rows_out)}] = {{\n{uint4s(rows_out, 2)}\n}};\n\n')
    f.write('// The text of every row of every line, twenty characters to a uint4.\n')
    f.write(f'static const uint4 TEXT_CHARS[{len(packed)}] = {{\n{uint4s(packed, 2)}\n}};\n\n')
    f.write('// Each line: up to three rows (start | length << 14 | width in 32nds of an em << 19), and how many.\n')
    f.write(f'static const uint4 QUOTES[{len(quotes)}] = {{\n{uint4s(quotes, 2)}\n}};\n')
print(f'{len(lines)} lines, {len(chars)} characters, {entries} table entries -> {out}')

if len(sys.argv) > 2:
    # The letters as the shader will see them, for checking by eye.
    sheet = Image.new('L', (COLS * 4 * 11, ROWS * 4 * 3), 0)
    for n, g in enumerate(glyphs):
        d = (g.astype(np.float32) / 15 - 0.5) * 2 * RANGE
        tile = Image.fromarray(((d < 0) * 255).astype(np.uint8)).resize((COLS * 4, ROWS * 4), Image.NEAREST)
        sheet.paste(tile, ((n % 11) * COLS * 4, (n // 11) * ROWS * 4))
    sheet.save(sys.argv[2])
