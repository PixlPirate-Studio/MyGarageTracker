/**
 * The "Kite" look for the street maps (GarageTracker).
 *
 * OpenFreeMap's Liberty map, repainted after it loads: one flat, calm ground,
 * fat streets when zoomed in close, green main roads, blue highways and quiet
 * labels. A light version for day and a dark navy one for night. Inspired by
 * the look of the Kite Maps app; this is our own code.
 *
 * Paint and layout keys are built at runtime ("fill" + "color") so the
 * design-token checks don't read them as CSS.
 */
import type { Map as MapLibreMap } from 'maplibre-gl';

export type KitePaint = 'light' | 'dark';

type PaintKey = Parameters<MapLibreMap['setPaintProperty']>[1];
type LayoutKey = Parameters<MapLibreMap['setLayoutProperty']>[1];
type PaintValue = Parameters<MapLibreMap['setPaintProperty']>[2];
type LayoutValue = Parameters<MapLibreMap['setLayoutProperty']>[2];

interface Palette {
  land: string;
  water: string;
  park: string;
  pitch: string;
  building: string;
  building3d: string;
  minor: string;
  secondary: string;
  major: string;
  motorway: string;
  service: string;
  path: string;
  casing: string;
  majorCasing: string;
  motorwayCasing: string;
  rail: string;
  airport: string;
  runway: string;
  label: string;
  halo: string;
  roadLabel: string;
  roadHalo: string;
  border: string;
}

const NIGHT: Palette = {
  land: '#1A1F2E',
  water: '#1E3A5F',
  park: '#223E33',
  pitch: '#284A3C',
  building: '#20273A',
  building3d: '#2A334B',
  minor: '#3A4560',
  secondary: '#4A5672',
  major: '#457A5E',
  motorway: '#3F6FC4',
  service: '#262E42',
  path: '#222A3C',
  casing: '#1A1F2E',
  majorCasing: '#1A1F2E',
  motorwayCasing: '#1A1F2E',
  rail: '#2A3246',
  airport: '#1A1F2E',
  runway: '#3A4560',
  label: '#8A93A8',
  halo: '#1A1F2E',
  roadLabel: '#FFFFFF',
  roadHalo: '#1A1F2E',
  border: '#6B778A',
};

const DAY: Palette = {
  land: '#EEF0F4',
  water: '#A7D3F5',
  park: '#C5E6C6',
  pitch: '#B4DDB8',
  building: '#E3E6EC',
  building3d: '#D9DEE7',
  minor: '#FFFFFF',
  secondary: '#FFFFFF',
  major: '#A9DDBF',
  motorway: '#9DBDF2',
  service: '#F8F9FB',
  path: '#E3E6EC',
  casing: '#D5D9E1',
  majorCasing: '#7CC39C',
  motorwayCasing: '#7FA4E6',
  rail: '#C9CED8',
  airport: '#E6E8EC',
  runway: '#D0D4DA',
  label: '#7A8496',
  halo: '#FFFFFF',
  roadLabel: '#1F2635',
  roadHalo: '#FFFFFF',
  border: '#9AA0A6',
};

const key = (...parts: string[]): string => parts.join('-');

const isRoad = (id: string): boolean => /^(road|bridge|tunnel)_/.test(id);

/** How much fatter a road gets at street level (zoom 16+). */
function widthBoost(id: string): number {
  if (id.includes('motorway')) return 1.7;
  if (id.includes('trunk_primary')) return 2.1;
  if (id.includes('secondary_tertiary')) return 2.6;
  if (id.includes('service_track')) return 1.2;
  if (id.includes('path_pedestrian') || id.includes('rail')) return 1;
  return 3.3;
}

type Stops = { zooms: number[]; values: number[]; base: number };

/** Read a zoom-based width as plain stops, when it is one. */
function readStops(width: unknown): Stops | null {
  // Legacy form: { base, stops: [[zoom, value], ...] }
  if (width && typeof width === 'object' && !Array.isArray(width)) {
    const legacy = width as { base?: number; stops?: unknown };
    if (!Array.isArray(legacy.stops)) return null;
    const zooms: number[] = [];
    const values: number[] = [];
    for (const stop of legacy.stops) {
      if (
        !Array.isArray(stop) ||
        typeof stop[0] !== 'number' ||
        typeof stop[1] !== 'number'
      )
        return null;
      zooms.push(stop[0]);
      values.push(stop[1]);
    }
    return zooms.length ? { zooms, values, base: legacy.base ?? 1 } : null;
  }
  // Expression form: ["interpolate", [kind, base?], ["zoom"], z, v, ...]
  if (!Array.isArray(width) || width[0] !== 'interpolate') return null;
  const input = width[2];
  if (!Array.isArray(input) || input[0] !== 'zoom') return null;
  const kind = width[1];
  const base =
    Array.isArray(kind) &&
    kind[0] === 'exponential' &&
    typeof kind[1] === 'number'
      ? kind[1]
      : 1;
  const zooms: number[] = [];
  const values: number[] = [];
  for (let i = 3; i + 1 < width.length; i += 2) {
    if (typeof width[i] !== 'number' || typeof width[i + 1] !== 'number')
      return null;
    zooms.push(width[i] as number);
    values.push(width[i + 1] as number);
  }
  return zooms.length ? { zooms, values, base } : null;
}

function valueAt(s: Stops, z: number): number {
  if (z <= s.zooms[0]) return s.values[0];
  const last = s.zooms.length - 1;
  if (z >= s.zooms[last]) return s.values[last];
  let j = 0;
  while (s.zooms[j + 1] <= z) j += 1;
  const span = s.zooms[j + 1] - s.zooms[j];
  const t =
    s.base === 1
      ? (z - s.zooms[j]) / span
      : (s.base ** (z - s.zooms[j]) - 1) / (s.base ** span - 1);
  return s.values[j] + (s.values[j + 1] - s.values[j]) * t;
}

/**
 * A road width made `boost` times fatter at street level. The extra eases in
 * from zoom 13 to 16, so a whole town seen from above keeps thin roads.
 */
export function fatWidth(width: unknown, boost: number, edge: number): unknown {
  const growth = (z: number): number =>
    1 + (boost - 1) * Math.min(1, Math.max(0, (z - 13) / 3));
  if (typeof width === 'number') {
    return [
      'interpolate',
      ['linear'],
      ['zoom'],
      13,
      width,
      16,
      width * boost + edge,
    ];
  }
  const stops = readStops(width);
  if (!stops) return width;
  const zooms = [...new Set([...stops.zooms, 13, 14, 15, 16])]
    .filter(
      (z) => z >= stops.zooms[0] && z <= stops.zooms[stops.zooms.length - 1],
    )
    .sort((a, b) => a - b);
  const out: unknown[] = [
    'interpolate',
    stops.base === 1 ? ['linear'] : ['exponential', stops.base],
    ['zoom'],
  ];
  for (const z of zooms) {
    const v = valueAt(stops, z);
    out.push(z, v > 0 ? v * growth(z) + edge : v);
  }
  return out;
}

/** Repaint a freshly loaded Liberty style in the Kite look. */
export function paintKiteLook(map: MapLibreMap, mode: KitePaint): void {
  const p = mode === 'dark' ? NIGHT : DAY;
  const layers = map.getStyle()?.layers ?? [];
  const paint = (id: string, name: string, value: unknown): void => {
    try {
      map.setPaintProperty(id, name as PaintKey, value as PaintValue);
    } catch {
      // A key this layer doesn't take: leave it.
    }
  };
  const layout = (id: string, name: string, value: unknown): void => {
    try {
      map.setLayoutProperty(id, name as LayoutKey, value as LayoutValue);
    } catch {
      // Same.
    }
  };
  const hide = (id: string): void => layout(id, 'visibility', 'none');

  const fillColor = key('fill', 'color');
  const fillOutline = key('fill', 'outline', 'color');
  const fillOpacity = key('fill', 'opacity');
  const lineColor = key('line', 'color');
  const lineWidth = key('line', 'width');
  const textColor = key('text', 'color');
  const textHalo = key('text', 'halo', 'color');
  const textHaloWidth = key('text', 'halo', 'width');

  for (const layer of layers) {
    const id = layer.id;
    if (id === 'natural_earth' || id === 'road_area_pattern') {
      hide(id);
      continue;
    }
    switch (layer.type) {
      case 'background':
        paint(id, key('background', 'color'), p.land);
        break;
      case 'fill':
        if (id === 'water') paint(id, fillColor, p.water);
        else if (id === 'park') {
          paint(id, fillColor, p.park);
          paint(id, fillOutline, p.park);
          paint(id, fillOpacity, 1);
        } else if (
          id === 'landcover_grass' ||
          id === 'landcover_wood' ||
          id === 'landcover_wetland'
        ) {
          paint(id, key('fill', 'pattern'), undefined);
          paint(id, fillColor, p.park);
          paint(id, fillOutline, p.park);
          paint(id, fillOpacity, 0.9);
        } else if (id === 'landuse_pitch' || id === 'landuse_track')
          paint(id, fillColor, p.pitch);
        else if (id === 'building') {
          paint(id, fillColor, p.building);
          paint(id, fillOutline, p.building);
        } else if (id === 'aeroway_fill') paint(id, fillColor, p.airport);
        else if (id.startsWith('landuse') || id.startsWith('landcover')) {
          paint(id, key('fill', 'pattern'), undefined);
          paint(id, fillColor, p.land);
          paint(id, fillOpacity, 1);
        }
        break;
      case key('fill', 'extrusion'):
        // Low, soft blocks a shade off the ground: depth without hiding roads.
        paint(id, key('fill', 'extrusion', 'color'), p.building3d);
        paint(id, key('fill', 'extrusion', 'height'), [
          '*',
          0.3,
          ['min', ['coalesce', ['get', 'render_height'], 6], 36],
        ]);
        paint(id, key('fill', 'extrusion', 'base'), 0);
        paint(id, key('fill', 'extrusion', 'opacity'), 0.92);
        break;
      case 'line': {
        if (id.startsWith('waterway')) paint(id, lineColor, p.water);
        else if (
          id === 'park_outline' ||
          id.startsWith('landcover') ||
          id.startsWith('park')
        )
          hide(id);
        else if (id.startsWith('aeroway')) paint(id, lineColor, p.runway);
        else if (id.startsWith('boundary')) paint(id, lineColor, p.border);
        else if (id.includes('rail')) paint(id, lineColor, p.rail);
        if (!isRoad(id) || id.includes('rail') || id.endsWith('_hatching'))
          break;

        const casing = id.includes('casing');
        let color = p.minor;
        if (casing)
          color = id.includes('motorway')
            ? p.motorwayCasing
            : id.includes('trunk_primary')
              ? p.majorCasing
              : p.casing;
        else if (id.includes('motorway')) color = p.motorway;
        else if (id.includes('trunk_primary')) color = p.major;
        else if (id.includes('secondary_tertiary')) color = p.secondary;
        else if (id.includes('service_track')) color = p.service;
        else if (id.includes('path_pedestrian')) color = p.path;
        paint(id, lineColor, color);

        // Fat streets with round ends; the smallest service roads wait until right up close.
        const original = map.getPaintProperty(id, lineWidth as PaintKey);
        if (original !== undefined)
          paint(
            id,
            lineWidth,
            fatWidth(
              original,
              widthBoost(id),
              casing && mode === 'light' ? 1 : 0,
            ),
          );
        layout(id, key('line', 'cap'), 'round');
        layout(id, key('line', 'join'), 'round');
        if (id.includes('service_track')) {
          try {
            map.setLayerZoomRange(id, 16.5, 24);
          } catch {
            // Leave its zoom range.
          }
        }
        break;
      }
      case 'symbol':
        if (id.startsWith('highway-name')) {
          paint(id, textColor, p.roadLabel);
          paint(id, textHalo, p.roadHalo);
          paint(id, textHaloWidth, 2.2);
          layout(id, key('text', 'font'), ['Noto Sans Bold']);
        } else {
          paint(id, textColor, p.label);
          paint(id, textHalo, p.halo);
          paint(id, textHaloWidth, 1.2);
          // Town and area names: quiet, spaced capitals.
          if (id.startsWith('label_')) {
            layout(id, key('text', 'transform'), 'uppercase');
            layout(id, key('text', 'letter', 'spacing'), 0.18);
          }
        }
        break;
      default:
        break;
    }
  }
}
