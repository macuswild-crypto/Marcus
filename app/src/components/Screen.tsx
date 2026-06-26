import React, { useState } from 'react';
import { ScrollView, StyleSheet, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { useTheme } from '../theme/ThemeContext';
import { spacing } from '../theme/colors';
import { AppHeader } from './AppHeader';
import { SettingsSheet } from './SettingsSheet';

export const Screen: React.FC<{
  title: string;
  subtitle?: string;
  children: React.ReactNode;
  scroll?: boolean;
  showMenu?: boolean;
  headerRight?: React.ReactNode;
}> = ({ title, subtitle, children, scroll = true, showMenu = true, headerRight }) => {
  const { palette } = useTheme();
  const [settingsOpen, setSettingsOpen] = useState(false);

  return (
    <SafeAreaView style={[styles.safe, { backgroundColor: palette.bg }]} edges={['top']}>
      <AppHeader
        title={title}
        subtitle={subtitle}
        onMenu={showMenu ? () => setSettingsOpen(true) : undefined}
        right={headerRight}
      />
      {scroll ? (
        <ScrollView
          contentContainerStyle={styles.content}
          showsVerticalScrollIndicator={false}
        >
          {children}
        </ScrollView>
      ) : (
        <View style={styles.flex}>{children}</View>
      )}
      <SettingsSheet visible={settingsOpen} onClose={() => setSettingsOpen(false)} />
    </SafeAreaView>
  );
};

const styles = StyleSheet.create({
  safe: { flex: 1 },
  flex: { flex: 1 },
  content: { padding: spacing.lg, paddingBottom: spacing.xxl * 2, gap: spacing.lg },
});
