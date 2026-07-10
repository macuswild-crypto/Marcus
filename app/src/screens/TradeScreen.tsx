import React from 'react';
import { Image, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { LinearGradient } from 'expo-linear-gradient';
import { Screen } from '../components/Screen';
import { Card, Pill, SectionTitle } from '../components/ui';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { useBot } from '../context/BotContext';
import { RISK_INFO, RiskMode, SCANNER_HITS, SYMBOLS } from '../data/mock';
import { HERO_IMAGE } from '../assets/heroImage';
import { SCREEN_BACKGROUNDS } from '../assets/backgrounds';

const RISKS: RiskMode[] = ['LOW', 'MEDIUM', 'HIGH', 'EDEN'];

const money = (n: number) =>
  `${n < 0 ? '-' : ''}$${Math.abs(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

export const TradeScreen: React.FC = () => {
  const { palette, accentHex } = useTheme();
  const { running, symbol, risk, trades, toggleRunning, setSymbol, setRisk, closeTrade, openPnl, equity } =
    useBot();

  const statusColor = running ? palette.blue : palette.textFaint;

  return (
    <Screen title="Sinai" subtitle="TRADING DESK" tone="blue" background={SCREEN_BACKGROUNDS.trade}>
      {/* HERO */}
      <Card gradient padded={false} style={styles.hero}>
        <LinearGradient colors={palette.heroGradient} style={styles.heroInner}>
          <View style={[styles.emblem, { borderColor: running ? accentHex : palette.border }]}>
            {HERO_IMAGE ? (
              <Image source={HERO_IMAGE} style={styles.emblemImg} resizeMode="cover" />
            ) : (
              <Ionicons name="sunny" size={54} color={accentHex} />
            )}
          </View>
          <Text style={styles.heroName}>SINAI</Text>
          <View style={styles.statusRow}>
            <View style={[styles.dot, { backgroundColor: statusColor }]} />
            <Text style={[styles.statusText, { color: statusColor }]}>
              {running ? 'BOT ACTIVE' : 'BOT PAUSED'}
            </Text>
          </View>
          <View style={styles.heroStatsRow}>
            <View style={styles.heroStat}>
              <Text style={styles.heroStatLabel}>Equity</Text>
              <Text style={styles.heroStatValue}>{money(equity)}</Text>
            </View>
            <View style={styles.heroDivider} />
            <View style={styles.heroStat}>
              <Text style={styles.heroStatLabel}>Open P/L</Text>
              <Text style={[styles.heroStatValue, { color: openPnl >= 0 ? palette.profit : palette.loss }]}>
                {money(openPnl)}
              </Text>
            </View>
          </View>
        </LinearGradient>
      </Card>

      {/* MASTER ON/OFF */}
      <Pressable
        onPress={toggleRunning}
        style={({ pressed }) => [
          styles.power,
          {
            backgroundColor: running ? palette.blueSoft : palette.surfaceAlt,
            borderColor: running ? accentHex : palette.border,
            opacity: pressed ? 0.9 : 1,
          },
        ]}
      >
        <View style={[styles.powerIcon, { backgroundColor: running ? accentHex : palette.border }]}>
          <Ionicons name="power" size={24} color="#fff" />
        </View>
        <View style={{ flex: 1 }}>
          <Text style={[styles.powerTitle, { color: palette.text }]}>
            {running ? 'Bot is running' : 'Bot is off'}
          </Text>
          <Text style={[styles.powerSub, { color: palette.textMuted }]}>
            Tap to {running ? 'pause' : 'start'} automated trading
          </Text>
        </View>
        <View style={[styles.toggleTrack, { backgroundColor: running ? accentHex : palette.border }]}>
          <View style={[styles.toggleThumb, { alignSelf: running ? 'flex-end' : 'flex-start' }]} />
        </View>
      </Pressable>

      {/* SYMBOL */}
      <View>
        <SectionTitle title="Symbol" />
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.rowGap}>
          {SYMBOLS.map((s) => (
            <Pill
              key={s.symbol}
              label={s.symbol}
              active={symbol === s.symbol}
              onPress={() => setSymbol(s.symbol)}
            />
          ))}
        </ScrollView>
        <Text style={[styles.symbolHint, { color: palette.textFaint }]}>
          {SYMBOLS.find((s) => s.symbol === symbol)?.label} · bot trades this market
        </Text>
      </View>

      {/* RISK */}
      <View>
        <SectionTitle title="Risk management" />
        <View style={styles.riskGrid}>
          {RISKS.map((r) => {
            const active = risk === r;
            const tint = r === 'EDEN' ? palette.red : accentHex;
            return (
              <Pressable
                key={r}
                onPress={() => setRisk(r)}
                style={[
                  styles.riskCell,
                  {
                    backgroundColor: active ? tint : palette.surface,
                    borderColor: active ? tint : palette.border,
                  },
                ]}
              >
                <Text style={[styles.riskLabel, { color: active ? '#fff' : palette.text }]}>
                  {RISK_INFO[r].label}
                </Text>
                <Text style={[styles.riskDetail, { color: active ? 'rgba(255,255,255,0.85)' : palette.textMuted }]}>
                  {RISK_INFO[r].detail}
                </Text>
              </Pressable>
            );
          })}
        </View>
      </View>

      {/* SCANNER */}
      <View>
        <SectionTitle
          title="Chart scanner"
          action={
            <View style={[styles.livePill, { borderColor: accentHex }]}>
              <View style={[styles.dot, { backgroundColor: accentHex }]} />
              <Text style={[styles.liveText, { color: accentHex }]}>LIVE</Text>
            </View>
          }
        />
        <Card>
          {SCANNER_HITS.map((hit, i) => (
            <View
              key={hit.symbol}
              style={[
                styles.scanRow,
                i < SCANNER_HITS.length - 1 && { borderBottomColor: palette.border, borderBottomWidth: StyleSheet.hairlineWidth },
              ]}
            >
              <View style={{ flex: 1 }}>
                <View style={styles.scanTop}>
                  <Text style={[styles.scanSym, { color: palette.text }]}>{hit.symbol}</Text>
                  <View
                    style={[
                      styles.sideTag,
                      { backgroundColor: hit.signal === 'BUY' ? palette.blueSoft : palette.redSoft },
                    ]}
                  >
                    <Text
                      style={{
                        color: hit.signal === 'BUY' ? palette.blue : palette.red,
                        fontWeight: '800',
                        fontSize: 11,
                      }}
                    >
                      {hit.signal}
                    </Text>
                  </View>
                  <Text style={[styles.scanTf, { color: palette.textFaint }]}>{hit.timeframe}</Text>
                </View>
                <View style={[styles.barTrack, { backgroundColor: palette.surfaceAlt }]}>
                  <View
                    style={[
                      styles.barFill,
                      { width: `${hit.strength}%`, backgroundColor: hit.signal === 'BUY' ? palette.blue : palette.red },
                    ]}
                  />
                </View>
              </View>
              <View style={styles.scanRight}>
                <Text style={[styles.scanScore, { color: palette.text }]}>{hit.strength}%</Text>
                <Text style={[styles.scanAdx, { color: palette.textMuted }]}>ADX {hit.adx.toFixed(1)}</Text>
              </View>
            </View>
          ))}
        </Card>
      </View>

      {/* OPEN TRADES */}
      <View>
        <SectionTitle title="Open trades" action={<Text style={{ color: palette.textMuted, fontWeight: '700' }}>{trades.length}</Text>} />
        {trades.length === 0 ? (
          <Card>
            <Text style={{ color: palette.textMuted, textAlign: 'center', paddingVertical: spacing.lg }}>
              No open trades right now.
            </Text>
          </Card>
        ) : (
          trades.map((t) => (
            <Card key={t.id} style={{ marginBottom: spacing.md }}>
              <View style={styles.tradeRow}>
                <View
                  style={[
                    styles.tradeSide,
                    { backgroundColor: t.side === 'BUY' ? palette.blueSoft : palette.redSoft },
                  ]}
                >
                  <Ionicons
                    name={t.side === 'BUY' ? 'arrow-up' : 'arrow-down'}
                    size={18}
                    color={t.side === 'BUY' ? palette.blue : palette.red}
                  />
                </View>
                <View style={{ flex: 1 }}>
                  <Text style={[styles.tradeSym, { color: palette.text }]}>{t.symbol}</Text>
                  <Text style={[styles.tradeMeta, { color: palette.textMuted }]}>
                    {t.side} · {t.lots} lots · {t.openedAt}
                  </Text>
                </View>
                <View style={{ alignItems: 'flex-end' }}>
                  <Text style={[styles.tradePnl, { color: t.pnl >= 0 ? palette.profit : palette.loss }]}>
                    {money(t.pnl)}
                  </Text>
                  <Pressable onPress={() => closeTrade(t.id)} hitSlop={8}>
                    <Text style={[styles.closeLink, { color: palette.textFaint }]}>Close</Text>
                  </Pressable>
                </View>
              </View>
            </Card>
          ))
        )}
      </View>
    </Screen>
  );
};

const styles = StyleSheet.create({
  hero: { marginBottom: spacing.xs },
  heroInner: { alignItems: 'center', paddingVertical: spacing.xl, paddingHorizontal: spacing.lg },
  emblem: {
    width: 104,
    height: 104,
    borderRadius: 52,
    borderWidth: 2,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: 'rgba(255,255,255,0.04)',
    overflow: 'hidden',
  },
  emblemImg: { width: '100%', height: '100%' },
  heroName: { color: '#fff', fontSize: 28, fontWeight: '900', letterSpacing: 4, marginTop: spacing.md },
  statusRow: { flexDirection: 'row', alignItems: 'center', gap: 6, marginTop: 6 },
  dot: { width: 8, height: 8, borderRadius: 4 },
  statusText: { fontSize: 12, fontWeight: '800', letterSpacing: 1 },
  heroStatsRow: { flexDirection: 'row', alignItems: 'center', marginTop: spacing.lg, gap: spacing.lg },
  heroStat: { alignItems: 'center', minWidth: 110 },
  heroStatLabel: { color: 'rgba(255,255,255,0.6)', fontSize: 12, fontWeight: '600' },
  heroStatValue: { color: '#fff', fontSize: 20, fontWeight: '900', marginTop: 2 },
  heroDivider: { width: 1, height: 34, backgroundColor: 'rgba(255,255,255,0.15)' },
  power: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: spacing.md,
    padding: spacing.md,
    borderRadius: radius.lg,
    borderWidth: 1,
  },
  powerIcon: { width: 46, height: 46, borderRadius: 23, alignItems: 'center', justifyContent: 'center' },
  powerTitle: { fontSize: 16, fontWeight: '800' },
  powerSub: { fontSize: 12, marginTop: 2 },
  toggleTrack: { width: 52, height: 30, borderRadius: 15, padding: 3, justifyContent: 'center' },
  toggleThumb: { width: 24, height: 24, borderRadius: 12, backgroundColor: '#fff' },
  rowGap: { gap: spacing.sm, paddingVertical: 2 },
  symbolHint: { fontSize: 12, marginTop: spacing.sm, fontWeight: '600' },
  riskGrid: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.md },
  riskCell: {
    width: '47.5%',
    borderRadius: radius.md,
    borderWidth: 1,
    padding: spacing.md,
  },
  riskLabel: { fontSize: 16, fontWeight: '800' },
  riskDetail: { fontSize: 12, marginTop: 2, fontWeight: '600' },
  livePill: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 5,
    borderWidth: 1,
    borderRadius: radius.pill,
    paddingHorizontal: 10,
    paddingVertical: 4,
  },
  liveText: { fontSize: 11, fontWeight: '800', letterSpacing: 1 },
  scanRow: { flexDirection: 'row', alignItems: 'center', gap: spacing.md, paddingVertical: spacing.md },
  scanTop: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, marginBottom: 8 },
  scanSym: { fontSize: 15, fontWeight: '800' },
  sideTag: { paddingHorizontal: 8, paddingVertical: 2, borderRadius: 6 },
  scanTf: { fontSize: 11, fontWeight: '700' },
  barTrack: { height: 6, borderRadius: 3, overflow: 'hidden' },
  barFill: { height: 6, borderRadius: 3 },
  scanRight: { alignItems: 'flex-end', minWidth: 64 },
  scanScore: { fontSize: 16, fontWeight: '800' },
  scanAdx: { fontSize: 11, fontWeight: '600', marginTop: 2 },
  tradeRow: { flexDirection: 'row', alignItems: 'center', gap: spacing.md },
  tradeSide: { width: 40, height: 40, borderRadius: 20, alignItems: 'center', justifyContent: 'center' },
  tradeSym: { fontSize: 16, fontWeight: '800' },
  tradeMeta: { fontSize: 12, marginTop: 2, fontWeight: '600' },
  tradePnl: { fontSize: 16, fontWeight: '800' },
  closeLink: { fontSize: 12, fontWeight: '700', marginTop: 2 },
});
