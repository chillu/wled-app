#!/usr/bin/env python3
"""
Parse WLED effects and palettes HTML documentation into structured JSON catalog.
"""

import json
import re
from html.parser import HTMLParser
from pathlib import Path


VOID_TAGS = {'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr'}

class TextExtractor(HTMLParser):
    """Extract text content from HTML, with optional tag filtering."""
    
    def __init__(self, ignore_tags=None):
        super().__init__()
        self.ignore_tags = set(ignore_tags or [])
        self.text_parts = []
        self.skip_depth = 0
    
    def handle_starttag(self, tag, attrs):
        if tag in self.ignore_tags:
            if tag in VOID_TAGS:
                # Void tags don't have content to skip, just ignore the tag itself
                pass
            else:
                self.skip_depth += 1
    
    def handle_endtag(self, tag):
        if tag in self.ignore_tags and tag not in VOID_TAGS:
            self.skip_depth -= 1
    
    def handle_data(self, data):
        if self.skip_depth == 0:
            self.text_parts.append(data)
    
    def get_text(self):
        return ''.join(self.text_parts).strip()


def strip_html(html, ignore_tags=None):
    """Remove HTML tags and return clean text."""
    parser = TextExtractor(ignore_tags=ignore_tags)
    parser.feed(html)
    return parser.get_text()


def parse_table_rows(html, start_marker='<tbody>', end_marker='</tbody>'):
    """Extract table rows from HTML section."""
    start = html.find(start_marker)
    end = html.find(end_marker, start)
    if start == -1 or end == -1:
        return []
    
    tbody = html[start:end + len(end_marker)]
    rows = []
    
    # Find all <tr> elements
    tr_start = 0
    while True:
        tr_start = tbody.find('<tr>', tr_start)
        if tr_start == -1:
            break
        tr_end = tbody.find('</tr>', tr_start)
        if tr_end == -1:
            break
        
        row_html = tbody[tr_start:tr_end + 5]
        cells = []
        
        # Find all <td> elements in this row
        td_start = 0
        while True:
            td_start = row_html.find('<td', td_start)
            if td_start == -1:
                break
            td_end = row_html.find('</td>', td_start)
            if td_end == -1:
                break
            
            cell_html = row_html[td_start:td_end + 5]
            # Extract content between <td...> and </td>
            content_start = cell_html.find('>') + 1
            content = cell_html[content_start:-5]
            cells.append(content.strip())
            td_start = td_end + 5
        
        if cells:
            rows.append(cells)
        
        tr_start = tr_end + 5
    
    return rows


def map_flags(flags_text):
    """Map flag symbols to numeric strings."""
    flags = []
    if '⋮' in flags_text:
        flags.append("1")
    if '▦' in flags_text:
        flags.append("2")
    if '♫' in flags_text:
        flags.append("4")
    if '💡' in flags_text:
        flags.append("8")
    return flags


def map_parameter_key(param_label, param_index, used_keys=None):
    """Map parameter label to WLED API key."""
    label_lower = param_label.lower().strip()
    used_keys = used_keys or set()
    
    # Standard parameters
    if label_lower == 'speed' and 'sx' not in used_keys:
        return 'sx'
    if label_lower == 'intensity' and 'ix' not in used_keys:
        return 'ix'
    
    # Custom parameters c1-c3, o1-o3
    custom_keys = ['c1', 'c2', 'c3', 'o1', 'o2', 'o3']
    for key in custom_keys:
        if key not in used_keys:
            return key
    
    # Fallback to sequential p-keys
    i = 1
    while f'p{i}' in used_keys:
        i += 1
    return f'p{i}'


def parse_parameters_from_html(params_html):
    """Parse parameters from HTML cell, handling both old and 16.0 formats."""
    if not params_html or strip_html(params_html) == '-':
        return []
    
    # Check if it's the 16.0 format with <br> separated items and <strong> labels
    if '<strong>' in params_html or '<br' in params_html.lower():
        # Split by <br> tags
        import re
        # Normalize br tags
        normalized = re.sub(r'<br\s*/?>', '\n', params_html, flags=re.IGNORECASE)
        parts = [p.strip() for p in normalized.split('\n') if p.strip()]
    else:
        # Old format: comma separated
        parts = [p.strip() for p in params_html.split(',')]
    
    parameters = []
    used_keys = set()
    
    for part in parts:
        if not part:
            continue
        
        # Extract label from <strong>Label:</strong> format
        label = strip_html(part)
        # Clean up extra whitespace
        label = ' '.join(label.split())
        
        if not label:
            continue
        
        key = map_parameter_key(label, 0, used_keys)
        used_keys.add(key)
        
        parameters.append({
            "key": key,
            "label": label,
            "description": label
        })
    
    return parameters


def parse_colors(colors_text):
    """Parse colors column into array and determine palette support."""
    has_palette = '🎨' in colors_text
    
    # Remove palette emoji and clean up
    clean = colors_text.replace('🎨', '').strip()
    
    if not clean or clean == '-':
        return [], has_palette
    
    # Split by comma
    colors = [c.strip() for c in clean.split(',')]
    return colors, has_palette


def parse_effects_table(html, start_pos, end_pos, default_palette=False):
    """Parse a single effects table from HTML."""
    table_html = html[start_pos:end_pos]
    rows = parse_table_rows(table_html)
    
    effects = []
    for row in rows:
        if len(row) < 6:
            continue
        
        try:
            effect_id = int(strip_html(row[0]))
        except ValueError:
            continue
        
        name = strip_html(row[1])
        description = strip_html(row[2], ignore_tags=['img', 'br'])
        flags = map_flags(row[3])
        colors, has_palette = parse_colors(strip_html(row[4]))
        # Pass raw HTML for parameters so we can handle <br> and <strong> tags
        parameters = parse_parameters_from_html(row[5])
        
        # 16.0 section note says all new effects support palettes except pacman
        if default_palette and name.lower() != 'pacman':
            has_palette = True
        
        # Build defaults (128 is WLED midpoint default)
        defaults = {}
        for param in parameters:
            defaults[param['key']] = 128
        
        effect = {
            "id": effect_id,
            "name": name,
            "description": description,
            "flags": flags,
            "colors": colors,
            "parameters": parameters,
            "palette": has_palette,
        }
        
        if defaults:
            effect["defaults"] = defaults
        
        effects.append(effect)
    
    return effects


def parse_effects(html_path):
    """Parse effects from WLED effects HTML documentation."""
    with open(html_path, 'r', encoding='utf-8') as f:
        html = f.read()
    
    effects = []
    
    # Parse main effects table (between <h2 id="effects"> and <h3 id="effects-available-since-160">)
    main_start = html.find('<h2 id="effects">Effects</h2>')
    v16_start = html.find('<h3 id="effects-available-since-160">Effects available since 16.0</h3>', main_start)
    retired_start = html.find('<h3 id="retired-effects">Retired Effects</h3>', main_start)
    
    if main_start != -1:
        # End of main section is either v16 heading or retired heading
        main_end = v16_start if v16_start != -1 else (retired_start if retired_start != -1 else len(html))
        effects.extend(parse_effects_table(html, main_start, main_end))
    
    # Parse 16.0 effects table
    if v16_start != -1:
        v16_end = retired_start if retired_start != -1 else len(html)
        effects.extend(parse_effects_table(html, v16_start, v16_end, default_palette=True))
    
    return effects


def parse_palettes(html_path):
    """Parse palettes from WLED palettes HTML documentation."""
    with open(html_path, 'r', encoding='utf-8') as f:
        html = f.read()
    
    # Find the palettes table
    palette_start = html.find('<h2 id="palettes">Palettes</h2>')
    if palette_start == -1:
        # Try without id
        palette_start = html.find('<h2>Palettes</h2>')
    
    if palette_start == -1:
        # Just find first table after some point
        palette_start = 0
    
    palette_end = html.find('<h2 id="custom-palettes">', palette_start)
    if palette_end == -1:
        palette_end = html.find('<h2 id="', palette_start + 1)
    if palette_end == -1:
        palette_end = len(html)
    
    palettes_html = html[palette_start:palette_end]
    rows = parse_table_rows(palettes_html)
    
    palettes = []
    for row in rows:
        if len(row) < 3:
            continue
        
        try:
            palette_id = int(strip_html(row[0]))
        except ValueError:
            continue
        
        name = strip_html(row[1])
        description = strip_html(row[2], ignore_tags=['img', 'br'])
        
        palettes.append({
            "id": palette_id,
            "name": name,
            "description": description
        })
    
    return palettes


def main():
    effects_path = '/Users/ingo/.local/share/opencode/tool-output/tool_e3545c7d700199J9edPEW5u3FE'
    palettes_path = '/Users/ingo/.local/share/opencode/tool-output/tool_e3545c930001K0UriBpT6riLGb'
    
    print("Parsing effects...")
    effects = parse_effects(effects_path)
    print(f"Found {len(effects)} effects")
    
    print("Parsing palettes...")
    palettes = parse_palettes(palettes_path)
    print(f"Found {len(palettes)} palettes")
    
    catalog = {
        "effects": effects,
        "palettes": palettes,
        "version": "0.14",
        "generatedAt": "2026-05-17"
    }
    
    # Determine output path - should be in the project resources
    output_path = Path('/Users/ingo/Projects/wled-app/WLEDApp/WLEDApp/Resources/effects-catalog.json')
    output_path.parent.mkdir(parents=True, exist_ok=True)
    
    with open(output_path, 'w', encoding='utf-8') as f:
        json.dump(catalog, f, indent=2, ensure_ascii=False)
    
    print(f"\nCatalog written to: {output_path}")
    print(f"Effects: {len(effects)}, Palettes: {len(palettes)}")
    
    # Print a sample effect for verification
    if effects:
        print("\nSample effect:")
        print(json.dumps(effects[0], indent=2, ensure_ascii=False))
    
    if palettes:
        print("\nSample palette:")
        print(json.dumps(palettes[0], indent=2, ensure_ascii=False))


if __name__ == '__main__':
    main()
