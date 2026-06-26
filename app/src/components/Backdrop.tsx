import React from 'react';
import { Image, ImageSourcePropType, StyleSheet, View } from 'react-native';
import { LinearGradient } from 'expo-linear-gradient';
import { useTheme } from '../theme/ThemeContext';
import { hexToRgba } from '../theme/colors';

export type Tone = 'blue' | 'red' | 'neutral';

/**
 * Full-screen background that creates each section's "atmosphere".
 * - If an image is provided, it is shown with a readable scrim on top.
 * - Otherwise a colored gradient (per tone) gives each tab its own mood.
 */
export const Backdrop: React.FC<{ image?: ImageSourcePropType | null; tone?: Tone }> = ({
  image,
  tone = 'blue',
}) => {
  const { palette } = useTheme();

  const toneTop =
    tone === 'red'
      ? hexToRgba(palette.red, palette.name === 'dark' ? 0.22 : 0.14)
      : tone === 'neutral'
      ? hexToRgba(palette.blue, palette.name === 'dark' ? 0.1 : 0.06)
      : hexToRgba(palette.blue, palette.name === 'dark' ? 0.24 : 0.14);

  return (
    <View style={[StyleSheet.absoluteFill, { backgroundColor: palette.bg }]} pointerEvents="none">
      {image ? (
        <>
          <Image source={image} style={StyleSheet.absoluteFill as any} resizeMode="cover" />
          <LinearGradient
            colors={[hexToRgba(palette.bg, 0.55), hexToRgba(palette.bg, 0.82), hexToRgba(palette.bg, 0.96)]}
            locations={[0, 0.55, 1]}
            style={StyleSheet.absoluteFill}
          />
        </>
      ) : (
        <LinearGradient colors={[toneTop, palette.bg]} style={StyleSheet.absoluteFill} />
      )}
    </View>
  );
};
