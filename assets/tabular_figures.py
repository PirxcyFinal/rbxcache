# Makes the Barlow fonts' digits tabular by default, so numbers in the scorebug, counts and
# the table line up. egui cannot turn on the 'tnum' feature, so the digits are pointed at the
# tabular glyphs the fonts already carry. Run once on the files from google/fonts (ofl/barlow,
# ofl/barlowcondensed), in place:
#   python tabular_figures.py Barlow-Regular.ttf Barlow-Medium.ttf BarlowCondensed-*.ttf
import sys
from fontTools.ttLib import TTFont

for path in sys.argv[1:]:
    font = TTFont(path)
    gsub = font['GSUB'].table
    lookups = {i for record in gsub.FeatureList.FeatureRecord if record.FeatureTag == 'tnum' for i in record.Feature.LookupListIndex}
    tabular = {}
    for i in lookups:
        for sub in gsub.LookupList.Lookup[i].SubTable:
            tabular.update(getattr(sub, 'mapping', {}))
    changed = 0
    for table in font['cmap'].tables:
        for code in range(ord('0'), ord('9') + 1):
            if code in table.cmap and table.cmap[code] in tabular:
                table.cmap[code] = tabular[table.cmap[code]]
                changed += 1
    assert changed, f'{path}: no tabular digits found'
    font.save(path)
    print(f'{path}: digits now tabular')
