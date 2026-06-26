// Sinai design system — primary palette: BLUE / RED / BLACK / WHITE
// Profit is shown in BLUE, loss in RED (keeps everything inside the brand palette).

export type AccentName = 'blue' | 'red';

export interface Palette {
  name: 'dark' | 'light';
  bg: string;
  bgElevated: string;
  surface: string;
  surfaceAlt: string;
  border: string;
  text: string;
  textMuted: string;
  textFaint: string;
  white: string;
  black: string;
  blue: string;
  blueSoft: string;
  blueDeep: string;
  red: string;
  redSoft: string;
  profit: string;
  loss: string;
  shadow: string;
  // gradient pairs
  heroGradient: [string, string];
  cardGradient: [string, string];
}

const BLUE = '#2F6BFF';
const BLUE_DEEP = '#1B3FB8';
const RED = '#FF3B4E';

export const darkPalette: Palette = {
  name: 'dark',
  bg: '#05070E',
  bgElevated: '#0A0E1A',
  surface: '#0E1422',
  surfaceAlt: '#151D30',
  border: '#1E2840',
  text: '#FFFFFF',
  textMuted: '#9AA4BC',
  textFaint: '#5B6480',
  white: '#FFFFFF',
  black: '#000000',
  blue: BLUE,
  blueSoft: 'rgba(47,107,255,0.16)',
  blueDeep: BLUE_DEEP,
  red: RED,
  redSoft: 'rgba(255,59,78,0.16)',
  profit: '#3B82F6',
  loss: RED,
  shadow: '#000000',
  heroGradient: ['#0B1530', '#05070E'],
  cardGradient: ['#121A2E', '#0C111E'],
};

export const lightPalette: Palette = {
  name: 'light',
  bg: '#F4F6FC',
  bgElevated: '#FFFFFF',
  surface: '#FFFFFF',
  surfaceAlt: '#EEF2FB',
  border: '#DEE4F0',
  text: '#070B14',
  textMuted: '#5A647C',
  textFaint: '#9AA1B5',
  white: '#FFFFFF',
  black: '#000000',
  blue: BLUE,
  blueSoft: 'rgba(47,107,255,0.12)',
  blueDeep: BLUE_DEEP,
  red: RED,
  redSoft: 'rgba(255,59,78,0.10)',
  profit: '#1D4ED8',
  loss: RED,
  shadow: '#9AA1B5',
  heroGradient: ['#1B3FB8', '#2F6BFF'],
  cardGradient: ['#FFFFFF', '#F1F5FF'],
};

export const accentColor = (palette: Palette, accent: AccentName): string =>
  accent === 'red' ? palette.red : palette.blue;

// Convert #RRGGBB to an rgba() string with the given alpha.
export const hexToRgba = (hex: string, alpha: number): string => {
  const h = hex.replace('#', '');
  const r = parseInt(h.substring(0, 2), 16);
  const g = parseInt(h.substring(2, 4), 16);
  const b = parseInt(h.substring(4, 6), 16);
  return `rgba(${r},${g},${b},${alpha})`;
};

export const spacing = {
  xs: 4,
  sm: 8,
  md: 12,
  lg: 16,
  xl: 24,
  xxl: 32,
};

export const radius = {
  sm: 10,
  md: 16,
  lg: 22,
  xl: 28,
  pill: 999,
};

export const font = {
  // System font stack keeps the bundle light while still looking clean.
  black: '900' as const,
  bold: '700' as const,
  semibold: '600' as const,
  medium: '500' as const,
  regular: '400' as const,
};
