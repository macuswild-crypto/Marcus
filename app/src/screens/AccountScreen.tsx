import React from 'react';
import { StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { Screen } from '../components/Screen';
import { Card, SectionTitle, StatTile } from '../components/ui';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { useAuth } from '../context/AuthContext';
import { useBot } from '../context/BotContext';
import { EQUITY_CURVE } from '../data/mock';
import { SCREEN_BACKGROUNDS } from '../assets/backgrounds';

const money = (n: number) =>
  `${n < 0 ? '-' : ''}$${Math.abs(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

export const AccountScreen: React.FC = () => {
  const { palette, accentHex } = useTheme();
  const { user } = useAuth();
  const { balance, equity, openPnl } = useBot();

  const start = EQUITY_CURVE[0].value;
  const last = EQUITY_CURVE[EQUITY_CURVE.length - 1].value;
  const growthAbs = last - start;
  const growthPct = (growthAbs / start) * 100;

  const max = Math.max(...EQUITY_CURVE.map((p) => p.value));
  const min = Math.min(...EQUITY_CURVE.map((p) => p.value));
  const range = max - min || 1;

  return (
    <Screen title="Account" subtitle="PERFORMANCE" tone="blue" background={SCREEN_BACKGROUNDS.account}>
      {/* LINKED ACCOUNT */}
      <Card gradient>
        <View style={styles.acctTop}>
          <View>
            <Text style={[styles.acctLabel, { color: palette.textMuted }]}>Linked MT5 account</Text>
            <Text style={[styles.acctNumber, { color: palette.text }]}>
              #{user?.login ?? '—'}
            </Text>
            <Text style={[styles.acctServer, { color: palette.textMuted }]}>{user?.server ?? 'Not linked'}</Text>
          </View>
          <View
            style={[
              styles.badge,
              { backgroundColor: user?.accountType === 'LIVE' ? palette.blueSoft : palette.redSoft },
            ]}
          >
            <Text
              style={{
                color: user?.accountType === 'LIVE' ? palette.blue : palette.red,
                fontWeight: '800',
                fontSize: 12,
              }}
            >
              {user?.accountType ?? 'DEMO'}
            </Text>
          </View>
        </View>
        <View style={[styles.divider, { backgroundColor: palette.border }]} />
        <Text style={[styles.balanceLabel, { color: palette.textMuted }]}>Equity</Text>
        <Text style={[styles.balance, { color: palette.text }]}>{money(equity)}</Text>
        <View style={styles.growthRow}>
          <Ionicons
            name={growthAbs >= 0 ? 'trending-up' : 'trending-down'}
            size={18}
            color={growthAbs >= 0 ? palette.profit : palette.loss}
          />
          <Text style={{ color: growthAbs >= 0 ? palette.profit : palette.loss, fontWeight: '800' }}>
            {money(growthAbs)} ({growthPct.toFixed(2)}%)
          </Text>
          <Text style={{ color: palette.textFaint, fontWeight: '600' }}>this week</Text>
        </View>
      </Card>

      {/* GROWTH CHART */}
      <View>
        <SectionTitle title="Account growth" />
        <Card>
          <View style={styles.chart}>
            {EQUITY_CURVE.map((p) => {
              const h = 40 + ((p.value - min) / range) * 120;
              const isLast = p.value === last;
              return (
                <View key={p.label} style={styles.barCol}>
                  <Text style={[styles.barVal, { color: palette.textFaint }]}>
                    {(p.value / 1000).toFixed(1)}k
                  </Text>
                  <View
                    style={[
                      styles.bar,
                      {
                        height: h,
                        backgroundColor: isLast ? accentHex : palette.surfaceAlt,
                        borderColor: isLast ? accentHex : palette.border,
                      },
                    ]}
                  />
                  <Text style={[styles.barLabel, { color: palette.textMuted }]}>{p.label}</Text>
                </View>
              );
            })}
          </View>
        </Card>
      </View>

      {/* STATS */}
      <View>
        <SectionTitle title="Summary" />
        <View style={styles.statRow}>
          <StatTile label="Balance" value={money(balance)} />
          <StatTile label="Open P/L" value={money(openPnl)} tint={openPnl >= 0 ? palette.profit : palette.loss} />
        </View>
        <View style={[styles.statRow, { marginTop: spacing.md }]}>
          <StatTile label="Win rate" value="68%" sub="last 50 trades" tint={palette.profit} />
          <StatTile label="Total growth" value={`+${growthPct.toFixed(1)}%`} sub="since start" tint={palette.profit} />
        </View>
      </View>

      <Text style={[styles.note, { color: palette.textFaint }]}>
        Figures are sample data. Once your MT5 account is linked through the VPS, this screen
        updates live with your real balance, equity and trade history.
      </Text>
    </Screen>
  );
};

const styles = StyleSheet.create({
  acctTop: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'flex-start' },
  acctLabel: { fontSize: 12, fontWeight: '600' },
  acctNumber: { fontSize: 22, fontWeight: '900', marginTop: 2 },
  acctServer: { fontSize: 13, fontWeight: '600', marginTop: 2 },
  badge: { paddingHorizontal: 12, paddingVertical: 6, borderRadius: radius.pill },
  divider: { height: 1, marginVertical: spacing.lg },
  balanceLabel: { fontSize: 13, fontWeight: '600' },
  balance: { fontSize: 34, fontWeight: '900', marginTop: 2 },
  growthRow: { flexDirection: 'row', alignItems: 'center', gap: 6, marginTop: spacing.sm },
  chart: { flexDirection: 'row', alignItems: 'flex-end', justifyContent: 'space-between', height: 200 },
  barCol: { alignItems: 'center', flex: 1, gap: 6 },
  bar: { width: 18, borderRadius: 6, borderWidth: 1 },
  barVal: { fontSize: 9, fontWeight: '700' },
  barLabel: { fontSize: 11, fontWeight: '700' },
  statRow: { flexDirection: 'row', gap: spacing.md },
  note: { fontSize: 12, lineHeight: 18, textAlign: 'center', marginTop: spacing.sm },
});
