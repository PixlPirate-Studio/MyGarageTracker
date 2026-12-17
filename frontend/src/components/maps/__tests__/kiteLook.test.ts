import { describe, expect, it, vi } from 'vitest';
import { fatWidth, paintKiteLook } from '../kiteLook';

describe('fatWidth', () => {
  it('keeps town-level widths and fattens street level', () => {
    expect(
      fatWidth(
        {
          base: 1.2,
          stops: [
            [12, 1],
            [20, 10],
          ],
        },
        3,
        0,
      ),
    ).toEqual([
      'interpolate',
      ['exponential', 1.2],
      ['zoom'],
      12,
      1,
      13,
      expect.closeTo(1.545, 2),
      14,
      expect.any(Number),
      15,
      expect.any(Number),
      16,
      expect.any(Number),
      20,
      30,
    ]);
  });

  it('turns a plain number into a zoom ramp', () => {
    expect(fatWidth(2, 2, 1)).toEqual([
      'interpolate',
      ['linear'],
      ['zoom'],
      13,
      2,
      16,
      5,
    ]);
  });

  it('leaves widths it cannot read alone', () => {
    const odd = ['case', ['get', 'x'], 1, 2];
    expect(fatWidth(odd, 3, 0)).toBe(odd);
  });
});

describe('paintKiteLook', () => {
  it('paints the ground, water and roads, and skips unknown keys quietly', () => {
    const setPaintProperty = vi.fn((id: string, _name?: string, _value?: unknown) => {
      if (id === 'boom') throw new Error('nope');
    });
    const map = {
      getStyle: () => ({
        layers: [
          { id: 'background', type: 'background' },
          { id: 'water', type: 'fill' },
          { id: 'road_motorway', type: 'line' },
          { id: 'boom', type: 'fill' },
        ],
      }),
      setPaintProperty,
      setLayoutProperty: vi.fn(),
      getPaintProperty: () => 2,
      setLayerZoomRange: vi.fn(),
    };
    paintKiteLook(map as never, 'dark');
    const calls = setPaintProperty.mock.calls.map((c) => [c[0], c[2]]);
    expect(calls).toContainEqual(['background', '#1A1F2E']);
    expect(calls).toContainEqual(['water', '#1E3A5F']);
    expect(calls).toContainEqual(['road_motorway', '#3F6FC4']);
  });
});
