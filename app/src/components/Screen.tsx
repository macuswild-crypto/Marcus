import React, { useState } from 'react';
import { ImageSourcePropType, ScrollView, StyleSheet, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { useTheme } from '../theme/ThemeContext';
import { spacing } from '../theme/colors';
import { AppHeader } from './AppHeader';
import { SettingsSheet } from './SettingsSheet';
import { Backdrop, Tone } from './Backdrop';

export const Screen: React.FC<{
  title: string;
  subtitle?: string;
  children: React.ReactNode;
  scroll?: boolean;
  showMenu?: boolean;
  headerRight?: React.ReactNode;
  tone?: Tone;
  background?: ImageSourcePropType | null;
}> = ({ title, subtitle, children, scroll = true, showMenu = true, headerRight, tone = 'blue', background }) => {
  const { palette } = useTheme();
  const [settingsOpen, setSettingsOpen] = useState(false);

  return (
    <View style={styles.root}>
      <Backdrop image={background} tone={tone} />
      <SafeAreaView style={styles.safe} edges={['top']}>
        <AppHeader
          title={title}
          subtitle={subtitle}
          onMenu={showMenu ? () => setSettingsOpen(true) : undefined}
          right={headerRight}
        />
        {scroll ? (
          <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
            {children}
          </ScrollView>
        ) : (
          <View style={styles.flex}>{children}</View>
        )}
        <SettingsSheet visible={settingsOpen} onClose={() => setSettingsOpen(false)} />
      </SafeAreaView>
    </View>
  );
};

const styles = StyleSheet.create({
  root: { flex: 1 },
  safe: { flex: 1, backgroundColor: 'transparent' },
  flex: { flex: 1 },
  content: { padding: spacing.lg, paddingBottom: spacing.xxl * 2, gap: spacing.lg },
});
