import React, { createContext, useContext, useEffect, useMemo, useState } from 'react';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {
  AccentName,
  Palette,
  accentColor,
  darkPalette,
  lightPalette,
} from './colors';

interface ThemeState {
  palette: Palette;
  accent: AccentName;
  accentHex: string;
  isDark: boolean;
  toggleMode: () => void;
  setAccent: (a: AccentName) => void;
}

const ThemeContext = createContext<ThemeState | undefined>(undefined);

const STORAGE_KEY = '@sinai_theme';

export const ThemeProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [isDark, setIsDark] = useState(true);
  const [accent, setAccentState] = useState<AccentName>('blue');

  useEffect(() => {
    (async () => {
      try {
        const raw = await AsyncStorage.getItem(STORAGE_KEY);
        if (raw) {
          const parsed = JSON.parse(raw);
          if (typeof parsed.isDark === 'boolean') setIsDark(parsed.isDark);
          if (parsed.accent === 'blue' || parsed.accent === 'red') setAccentState(parsed.accent);
        }
      } catch {
        // ignore — fall back to defaults
      }
    })();
  }, []);

  const persist = (next: { isDark: boolean; accent: AccentName }) => {
    AsyncStorage.setItem(STORAGE_KEY, JSON.stringify(next)).catch(() => {});
  };

  const toggleMode = () => {
    setIsDark((prev) => {
      persist({ isDark: !prev, accent });
      return !prev;
    });
  };

  const setAccent = (a: AccentName) => {
    setAccentState(a);
    persist({ isDark, accent: a });
  };

  const value = useMemo<ThemeState>(() => {
    const palette = isDark ? darkPalette : lightPalette;
    return {
      palette,
      accent,
      accentHex: accentColor(palette, accent),
      isDark,
      toggleMode,
      setAccent,
    };
  }, [isDark, accent]);

  return <ThemeContext.Provider value={value}>{children}</ThemeContext.Provider>;
};

export const useTheme = (): ThemeState => {
  const ctx = useContext(ThemeContext);
  if (!ctx) throw new Error('useTheme must be used within ThemeProvider');
  return ctx;
};
