import React from 'react';
import {
  ActivityIndicator,
  Pressable,
  StyleProp,
  StyleSheet,
  Text,
  View,
  ViewStyle,
} from 'react-native';
import { LinearGradient } from 'expo-linear-gradient';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';

export const Card: React.FC<{
  children: React.ReactNode;
  style?: StyleProp<ViewStyle>;
  gradient?: boolean;
  padded?: boolean;
}> = ({ children, style, gradient, padded = true }) => {
  const { palette } = useTheme();
  const base: ViewStyle = {
    borderRadius: radius.lg,
    borderWidth: 1,
    borderColor: palette.border,
    padding: padded ? spacing.lg : 0,
    overflow: 'hidden',
  };
  if (gradient) {
    return (
      <LinearGradient
        colors={palette.cardGradient}
        start={{ x: 0, y: 0 }}
        end={{ x: 1, y: 1 }}
        style={[base, style]}
      >
        {children}
      </LinearGradient>
    );
  }
  return <View style={[base, { backgroundColor: palette.surface }, style]}>{children}</View>;
};

export const SectionTitle: React.FC<{ title: string; action?: React.ReactNode }> = ({
  title,
  action,
}) => {
  const { palette } = useTheme();
  return (
    <View style={styles.sectionRow}>
      <Text style={[styles.sectionTitle, { color: palette.text }]}>{title}</Text>
      {action}
    </View>
  );
};

export const Pill: React.FC<{
  label: string;
  active?: boolean;
  color?: string;
  onPress?: () => void;
  compact?: boolean;
}> = ({ label, active, color, onPress, compact }) => {
  const { palette, accentHex } = useTheme();
  const tint = color ?? accentHex;
  return (
    <Pressable
      onPress={onPress}
      style={({ pressed }) => [
        styles.pill,
        compact && { paddingVertical: 6, paddingHorizontal: 12 },
        {
          backgroundColor: active ? tint : palette.surfaceAlt,
          borderColor: active ? tint : palette.border,
          opacity: pressed ? 0.85 : 1,
        },
      ]}
    >
      <Text
        style={{
          color: active ? '#FFFFFF' : palette.textMuted,
          fontWeight: '700',
          fontSize: 13,
        }}
      >
        {label}
      </Text>
    </Pressable>
  );
};

export const PrimaryButton: React.FC<{
  label: string;
  onPress?: () => void;
  color?: string;
  loading?: boolean;
  disabled?: boolean;
  style?: StyleProp<ViewStyle>;
}> = ({ label, onPress, color, loading, disabled, style }) => {
  const { accentHex } = useTheme();
  const bg = color ?? accentHex;
  return (
    <Pressable
      onPress={onPress}
      disabled={disabled || loading}
      style={({ pressed }) => [
        styles.button,
        { backgroundColor: bg, opacity: disabled ? 0.5 : pressed ? 0.9 : 1 },
        style,
      ]}
    >
      {loading ? (
        <ActivityIndicator color="#fff" />
      ) : (
        <Text style={styles.buttonText}>{label}</Text>
      )}
    </Pressable>
  );
};

export const StatTile: React.FC<{
  label: string;
  value: string;
  tint?: string;
  sub?: string;
}> = ({ label, value, tint, sub }) => {
  const { palette } = useTheme();
  return (
    <View style={[styles.stat, { backgroundColor: palette.surfaceAlt, borderColor: palette.border }]}>
      <Text style={[styles.statLabel, { color: palette.textMuted }]}>{label}</Text>
      <Text style={[styles.statValue, { color: tint ?? palette.text }]}>{value}</Text>
      {sub ? <Text style={[styles.statSub, { color: palette.textFaint }]}>{sub}</Text> : null}
    </View>
  );
};

const styles = StyleSheet.create({
  sectionRow: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    marginBottom: spacing.md,
  },
  sectionTitle: { fontSize: 17, fontWeight: '800', letterSpacing: 0.2 },
  pill: {
    paddingVertical: 9,
    paddingHorizontal: 16,
    borderRadius: radius.pill,
    borderWidth: 1,
  },
  button: {
    height: 54,
    borderRadius: radius.md,
    alignItems: 'center',
    justifyContent: 'center',
  },
  buttonText: { color: '#fff', fontWeight: '800', fontSize: 16, letterSpacing: 0.3 },
  stat: {
    flex: 1,
    borderRadius: radius.md,
    borderWidth: 1,
    padding: spacing.md,
  },
  statLabel: { fontSize: 12, fontWeight: '600', marginBottom: 4 },
  statValue: { fontSize: 20, fontWeight: '800' },
  statSub: { fontSize: 11, marginTop: 2, fontWeight: '600' },
});
