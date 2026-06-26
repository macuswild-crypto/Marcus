import React, { useMemo, useState } from 'react';
import { ScrollView, StyleSheet, Text, useColorScheme, View } from 'react-native';
import { WebView } from 'react-native-webview';
import { Screen } from '../components/Screen';
import { Pill } from '../components/ui';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { SYMBOLS } from '../data/mock';
import { useBot } from '../context/BotContext';

const TIMEFRAMES = [
  { label: '15m', value: '15' },
  { label: '30m', value: '30' },
  { label: '1H', value: '60' },
  { label: '4H', value: '240' },
  { label: '1D', value: 'D' },
];

// Chart follows the PHONE's system theme: pure black (dark) or pure white (light).
const buildChartHtml = (tvSymbol: string, interval: string, systemDark: boolean) => {
  const bg = systemDark ? '#000000' : '#FFFFFF';
  return `<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
  <style>html,body,#tv{height:100%;margin:0;padding:0;background:${bg};}</style>
</head>
<body>
  <div id="tv"></div>
  <script src="https://s3.tradingview.com/tv.js"></script>
  <script>
    new TradingView.widget({
      "container_id": "tv",
      "symbol": "${tvSymbol}",
      "interval": "${interval}",
      "autosize": true,
      "timezone": "Etc/UTC",
      "theme": "${systemDark ? 'dark' : 'light'}",
      "style": "1",
      "locale": "en",
      "toolbar_bg": "${bg}",
      "hide_top_toolbar": false,
      "hide_legend": false,
      "allow_symbol_change": false,
      "withdateranges": true,
      "save_image": false,
      "studies": ["ADX@tv-basicstudies"]
    });
  </script>
</body>
</html>`;
};

export const MarketsScreen: React.FC = () => {
  const { palette } = useTheme();
  const systemScheme = useColorScheme();
  const systemDark = systemScheme !== 'light'; // default to dark if unknown
  const { symbol, setSymbol } = useBot();
  const [interval, setInterval] = useState('60');

  const active = SYMBOLS.find((s) => s.symbol === symbol) ?? SYMBOLS[0];
  const html = useMemo(
    () => buildChartHtml(active.tv, interval, systemDark),
    [active.tv, interval, systemDark],
  );
  const chartBg = systemDark ? '#000000' : '#FFFFFF';

  return (
    <Screen title="Markets" subtitle="LIVE CHARTS" scroll={false} tone="neutral">
      <View style={styles.container}>
        {/* Symbol selector */}
        <ScrollView
          horizontal
          showsHorizontalScrollIndicator={false}
          contentContainerStyle={styles.rowGap}
          style={styles.symbolBar}
        >
          {SYMBOLS.map((s) => (
            <Pill key={s.symbol} label={s.symbol} active={symbol === s.symbol} onPress={() => setSymbol(s.symbol)} />
          ))}
        </ScrollView>

        <Text style={[styles.activeLabel, { color: palette.textMuted }]}>{active.label}</Text>

        {/* Timeframes */}
        <View style={styles.tfRow}>
          {TIMEFRAMES.map((tf) => (
            <Pill
              key={tf.value}
              label={tf.label}
              compact
              active={interval === tf.value}
              onPress={() => setInterval(tf.value)}
            />
          ))}
        </View>

        {/* Chart */}
        <View style={[styles.chartWrap, { borderColor: palette.border, backgroundColor: chartBg }]}>
          <WebView
            key={`${active.tv}-${interval}-${systemDark}`}
            originWhitelist={['*']}
            source={{ html }}
            style={{ backgroundColor: chartBg }}
            javaScriptEnabled
            domStorageEnabled
            startInLoadingState
            scrollEnabled={false}
          />
        </View>

        <Text style={[styles.note, { color: palette.textFaint }]}>
          Charts follow your phone's light/dark setting · ADX(14) overlaid to match the bot.
        </Text>
      </View>
    </Screen>
  );
};

const styles = StyleSheet.create({
  container: { flex: 1, paddingHorizontal: spacing.lg, paddingTop: spacing.xs },
  symbolBar: { flexGrow: 0 },
  rowGap: { gap: spacing.sm, paddingVertical: 2 },
  activeLabel: { fontSize: 13, fontWeight: '700', marginTop: spacing.md },
  tfRow: { flexDirection: 'row', gap: spacing.sm, marginTop: spacing.md, marginBottom: spacing.md },
  chartWrap: { flex: 1, borderRadius: radius.lg, borderWidth: 1, overflow: 'hidden' },
  note: { fontSize: 11, lineHeight: 16, textAlign: 'center', paddingVertical: spacing.md },
});
