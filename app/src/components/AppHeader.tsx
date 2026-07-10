import React from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useTheme } from '../theme/ThemeContext';
import { spacing } from '../theme/colors';

export const AppHeader: React.FC<{
  title: string;
  subtitle?: string;
  onMenu?: () => void;
  right?: React.ReactNode;
}> = ({ title, subtitle, onMenu, right }) => {
  const { palette, accentHex } = useTheme();
  return (
    <View style={styles.wrap}>
      <View style={styles.left}>
        {onMenu ? (
          <Pressable
            onPress={onMenu}
            hitSlop={10}
            style={({ pressed }) => [
              styles.menuBtn,
              { backgroundColor: palette.surfaceAlt, borderColor: palette.border, opacity: pressed ? 0.7 : 1 },
            ]}
          >
            <Ionicons name="menu" size={22} color={palette.text} />
          </Pressable>
        ) : null}
        <View>
          <Text style={[styles.title, { color: palette.text }]}>{title}</Text>
          {subtitle ? (
            <Text style={[styles.subtitle, { color: accentHex }]}>{subtitle}</Text>
          ) : null}
        </View>
      </View>
      {right}
    </View>
  );
};

const styles = StyleSheet.create({
  wrap: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: spacing.lg,
    paddingTop: spacing.sm,
    paddingBottom: spacing.md,
  },
  left: { flexDirection: 'row', alignItems: 'center', gap: spacing.md },
  menuBtn: {
    width: 42,
    height: 42,
    borderRadius: 12,
    alignItems: 'center',
    justifyContent: 'center',
    borderWidth: 1,
  },
  title: { fontSize: 22, fontWeight: '900', letterSpacing: 0.3 },
  subtitle: { fontSize: 12, fontWeight: '700', marginTop: 1, letterSpacing: 1 },
});
