import re
from pathlib import Path


PRESENTATION = Path('submodules/TelegramPresentationData/Sources')
SPEC_FILE = PRESENTATION / 'SkygramStyleSpec.swift'
THEME_FILE = PRESENTATION / 'SkygramVisualTheme.swift'
STYLE_FILE = Path('Swiftgram/SGSimpleSettings/Sources/SkygramVisualStyle.swift')
CONTROLLER_FILE = Path('Swiftgram/SGSettingsUI/Sources/SkygramVisualStyleController.swift')

STYLES = {
    'SkygramDefaultSpec': 'SkygramStyleSpec.swift',
    'SkygramMaterialSpec': 'SkygramStyleMaterial.swift',
    'SkygramNothingSpec': 'SkygramStyleNothing.swift',
    'SkygramIMessageSpec': 'SkygramStyleIMessage.swift',
}

THRESHOLDS = [
    ('foreground', 'background', 7.0),
    ('secondary', 'background', 4.5),
    ('outgoingText', 'outgoingFill', 4.5),
    ('incomingText', 'incomingFill', 4.5),
    ('accent', 'background', 3.0),
]

PALETTE_FIELDS = ['background', 'surface', 'raised', 'border', 'foreground', 'secondary', 'accent',
                  'outgoingFill', 'outgoingText', 'incomingFill', 'incomingText']

# Material derives six palette tokens from skygramMaterialPalette; everything else stays a literal here.
DYNAMIC_LIMIT = 3


def isolated(text):
    depth = 0
    start = 0
    quote = None
    for index, character in enumerate(text):
        if quote is not None:
            if character == quote:
                quote = None
        elif character in '"\'':
            quote = character
        elif character in '([{':
            depth += 1
        elif character in ')]}':
            depth -= 1
        elif character == ',' and depth == 0:
            yield text[start:index]
            start = index + 1
    yield text[start:]


def init_body(text):
    start = text.index('    public init(')
    opening = text.index('{', text.index(')', start))
    depth = 0
    for index in range(opening, len(text)):
        if text[index] == '{':
            depth += 1
        elif text[index] == '}':
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise ValueError('SkygramStyleSpec.init has no closing brace')


def spec_fields(body):
    fields = []
    for parameter in isolated(body[body.index('(') + 1:body.index(')')]):
        if '=' in parameter:
            continue
        for name in re.findall(r'(\w+):\s*[\w.?\[\]]+', parameter):
            if not fields or fields[-1] != name:
                fields.append(name)
    if len(fields) < 2:
        raise ValueError('SkygramStyleSpec.init lists no parameters')
    return fields


def style_path(source, style):
    return source / PRESENTATION / STYLES[style]


def check_files(source):
    for name in STYLES.values():
        assert (source / PRESENTATION / name).is_file(), 'Missing interface style file ' + name
        assert (source / PRESENTATION / name).read_text(encoding='utf-8').strip(), 'Interface style file ' + name + ' is empty'
    spec = (source / SPEC_FILE).read_text(encoding='utf-8')
    assert 'public struct SkygramStyleSpec' in spec, 'SkygramStyleSpec is declared where the styles cannot see it'
    assert re.search(r'public init\(.*\)', init_body(spec), re.S), 'SkygramStyleSpec needs a public init'
    assert 'public enum SkygramStyleSpecs' in spec, 'SkygramStyleSpecs keeps the per-style tokens together'
    assert re.search(r'static func spec\(for style: SkygramVisualStyle', spec), 'SkygramStyleSpecs.spec resolves a style'
    assert re.search(r'static func current\(dark: Bool\)', spec), 'SkygramStyleSpecs.current resolves the style selected at launch'


def style_cases(source):
    text = (source / STYLE_FILE).read_text(encoding='utf-8')
    declaration = text[text.index('public enum SkygramVisualStyle'):]
    declaration = declaration[:declaration.index('}')]
    cases = re.search(r'^\s*case ([^\n]+)', declaration, re.M)
    if cases is None:
        raise ValueError('SkygramVisualStyle lists no cases')
    return [name.strip() for name in cases.group(1).split(',') if name.strip()]


def spec_switch(source):
    text = (source / SPEC_FILE).read_text(encoding='utf-8')
    start = text.index('static func spec(for style: SkygramVisualStyle')
    body = text[start:text.index('\n    }', start)]
    labels = []
    for line in body.splitlines():
        match = re.match(r'\s*case ([^:]+):', line)
        if match is not None:
            labels.extend(re.findall(r'\.(\w+)', match.group(1)))
    assert 'default' not in body, 'SkygramStyleSpecs.spec hides a missing style behind default'
    return labels


def check_coverage(source):
    cases = style_cases(source)
    assert len(cases) >= 2, 'SkygramVisualStyle should offer several styles'
    labels = spec_switch(source)
    missing = [case for case in cases if case not in labels]
    assert not missing, 'SkygramStyleSpecs.spec does not cover ' + ', '.join(missing)
    spec_text = (source / SPEC_FILE).read_text(encoding='utf-8')
    assert 'SkygramVisualStyle.current' in spec_text, 'SkygramStyleSpecs.current must read the currently selected style'
    assert '.atLaunch' not in spec_text, 'SkygramStyleSpecs must not freeze the launch snapshot'


def style_body(text, style):
    """Only the style's own enum: files may host more than one spec (the default one lives with the struct)."""
    return text[text.index('enum ' + style + ' {'):]


def isolation_body(text, style):
    """Everything the style file declares outside make: helpers and signatures may not read the selected style."""
    start = text.index('enum ' + style + ' {')
    return text[start:text.index('{', text.index('static func make', start))]


def check_style_isolation(source):
    for style in STYLES:
        text = isolation_body(style_path(source, style).read_text(encoding='utf-8'), style)
        assert 'SkygramVisualStyle' not in text, style + ' reads the selected style instead of its parameters'
        assert '.atLaunch' not in text, style + ' reads the launch snapshot instead of its parameters'


def check_signatures(source):
    for style in STYLES:
        text = style_path(source, style).read_text(encoding='utf-8')
        own = text[text.index('enum ' + style + ' {'):]
        assert own.count('static func make(') == 1, style + ' must expose exactly one make'
        assert 'SkygramStyleSpec(' in own, style + ' must build its tokens'


def calls(text):
    """The arguments of every SkygramStyleSpec(...) initializer in a style file."""
    found = []
    for match in re.finditer(r'(?<![\w.])SkygramStyleSpec\(', text):
        depth = 0
        for index in range(match.end() - 1, len(text)):
            if text[index] in '([{':
                depth += 1
            elif text[index] in ')]}':
                depth -= 1
                if depth == 0:
                    break
        else:
            raise ValueError('A SkygramStyleSpec initializer is not closed')
        found.append(text[match.end():index])
    return found


def check_fields(source):
    fields = spec_fields(init_body((source / SPEC_FILE).read_text(encoding='utf-8')))
    for style in STYLES:
        text = style_path(source, style).read_text(encoding='utf-8')
        built = calls(style_body(text, style))
        assert len(built) == 1, style + ' must build exactly one SkygramStyleSpec'
        labels = []
        for argument in isolated(built[0]):
            match = re.match(r'\s*(\w+):\s*\S', argument, re.S)
            if match is None:
                raise ValueError(style + ' has an argument without a label: ' + argument.strip()[:40])
            labels.append(match.group(1))
        missing = [field for field in fields if field not in labels]
        unknown = [label for label in labels if label not in fields]
        assert not missing, style + ' leaves ' + ', '.join(missing) + ' without a token'
        assert not unknown, style + ' passes unknown tokens: ' + ', '.join(unknown)
        assert len(labels) == len(set(labels)), style + ' passes the same token twice'


COLOR = r'(?:UIColor\(rgb: 0x[0-9A-Fa-f]{6}\)|UIColor\.(?:white|black)|0x[0-9A-Fa-f]{6})'
PAIR = re.compile(r'(dark|!dark) \? (' + COLOR + r') : (' + COLOR + r')')


def color_of(token):
    if token.endswith('.white'):
        return 0xffffff
    if token.endswith('.black'):
        return 0x000000
    return int(re.search(r'0x([0-9A-Fa-f]{6})', token).group(1), 16)


def resolve_pair(match):
    first, second = color_of(match.group(2)), color_of(match.group(3))
    return (second, first) if match.group(1) == 'dark' else (first, second)


def resolve(value):
    """Return (light, dark) ARGB literals for a token, or None when it is computed elsewhere."""
    text = value.strip()
    if text.startswith('(') and text.endswith(')'):
        text = text[1:-1].strip()
    if re.fullmatch(COLOR, text):
        color = color_of(text)
        return color, color
    match = PAIR.fullmatch(text)
    if match is None:
        wrapper = re.fullmatch(r'UIColor\(rgb: (.+)\)', text)
        match = PAIR.fullmatch(wrapper.group(1).strip()) if wrapper is not None else None
    return resolve_pair(match) if match is not None else None


def local(text, name):
    match = re.search(r'\blet ' + name + r'\s*(?::[^=\n]+)?=\s*(.+)', text)
    return match.group(1).strip() if match is not None else None


def assignments(text):
    """Map each SkygramStyleSpec label to its resolved (light, dark) literal or None."""
    result = {}
    for argument in isolated(calls(text)[0]):
        match = re.match(r'\s*(\w+):\s*(\S.*)', argument, re.S)
        if match is None:
            continue
        label, value = match.group(1), match.group(2).strip()
        if resolve(value) is not None:
            result[label] = resolve(value)
            continue
        if label not in PALETTE_FIELDS:
            result[label] = value
            continue
        shorthand = re.fullmatch(r'([A-Za-z_]\w*)(?:\.\w+)?', value)
        source = local(text, shorthand.group(1)) if shorthand is not None else None
        result[label] = resolve(source) if source is not None else None
    return result


def luminance(value):
    channels = [((value >> shift) & 0xFF) / 255.0 for shift in (16, 8, 0)]
    linear = [channel / 12.92 if channel <= 0.03928 else ((channel + 0.055) / 1.055) ** 2.4 for channel in channels]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def contrast(first, second):
    high, low = sorted([luminance(first), luminance(second)], reverse=True)
    return (high + 0.05) / (low + 0.05)


def check_palettes(source):
    for style in STYLES:
        raw = style_path(source, style).read_text(encoding='utf-8')
        values = assignments(style_body(raw, style))
        for name in PALETTE_FIELDS:
            assert name in values, style + ' does not set ' + name
        dynamic = [name for name in PALETTE_FIELDS if values[name] is None]
        assert len(dynamic) <= DYNAMIC_LIMIT, style + ' computes ' + ', '.join(dynamic) + ' outside its own literals'
        check_contrast(style, {name: values[name] for name in PALETTE_FIELDS if values[name] is not None})


def check_contrast(style, colours):
    problems = []
    for theme, label in enumerate(('light', 'dark')):
        for first, second, minimum in THRESHOLDS:
            if first not in colours or second not in colours:
                continue
            ratio = contrast(colours[first][theme], colours[second][theme])
            if ratio + 1e-9 < minimum:
                problems.append(f'{first}/{second} is {ratio:.2f}:1 in the {label} theme, WCAG asks for {minimum}:1')
    assert not problems, style + ': ' + '; '.join(problems)


def double(text, name):
    match = re.search(r'\b' + name + r':\s*(-?[\d.]+)', text)
    if match is None:
        raise ValueError(name + ' has no numeric value')
    return float(match.group(1))


def boolean(text, name):
    match = re.search(r'\b' + name + r':\s*(true|false)', text)
    if match is None:
        raise ValueError(name + ' has no boolean value')
    return match.group(1) == 'true'


def check_uniqueness(source):
    corners = {}
    for style in STYLES:
        text = style_path(source, style).read_text(encoding='utf-8')
        corner = double(text, 'bubbleCorner')
        auxiliary = double(text, 'bubbleAuxiliaryCorner')
        assert 4.0 <= corner <= 28.0, style + ' bubbleCorner ' + str(corner) + ' is outside 4...28'
        assert 0.0 <= auxiliary <= corner, style + ' bubbleAuxiliaryCorner must not exceed bubbleCorner'
        corners.setdefault(corner, []).append(style)
    imessage = style_path(source, 'SkygramIMessageSpec').read_text(encoding='utf-8')
    assert boolean(imessage, 'bubbleTails'), 'iMessage bubbles keep their tails'
    assert not boolean(imessage, 'bubbleBorder'), 'iMessage bubbles have no border'
    nothing = style_path(source, 'SkygramNothingSpec').read_text(encoding='utf-8')
    assert boolean(nothing, 'monospacedTitles'), 'Nothing titles are monospaced'
    material = style_path(source, 'SkygramMaterialSpec').read_text(encoding='utf-8')
    assert re.search(r'\btabIndicator:\s*\.capsule', material), 'Material tabs use a capsule indicator'
    shared = {corner: styles for corner, styles in corners.items() if len(styles) > 1}
    assert not shared, 'Styles must not share a bubble corner: ' + repr(shared)


def check_settings_preview(source):
    assert (source / CONTROLLER_FILE).is_file(), 'Missing the settings preview of the interface styles'
    text = (source / CONTROLLER_FILE).read_text(encoding='utf-8')
    assert 'SkygramStyleSpecs.spec(for:' in text or 'ThemeTokensProvider' in text, 'The settings preview must render the style tokens'
    for pattern in ('isNothing ?', 'isMaterial ?'):
        assert pattern not in text, 'The settings preview draws its own literals for ' + pattern


def check_theme_uses_spec(source):
    assert (source / THEME_FILE).is_file(), 'Missing the theme that applies the interface styles'
    text = (source / THEME_FILE).read_text(encoding='utf-8')
    assert re.search(r'SkygramStyleSpecs\.current\(dark:', text, re.S), 'The theme must read the specification of the selected style'
    assert 'skygramStyleHighlight(' in text, 'The theme must derive the pressed bubble from the style fill'


def check_style_specs(source: Path):
    source = Path(source)
    check_files(source)
    check_coverage(source)
    check_style_isolation(source)
    check_signatures(source)
    check_fields(source)
    check_palettes(source)
    check_uniqueness(source)
    check_settings_preview(source)
    check_theme_uses_spec(source)
    print('Interface styles checked: ' + ', '.join(style.removesuffix('Spec') for style in STYLES), flush=True)
