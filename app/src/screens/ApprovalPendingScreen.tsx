import React from 'react';
import { StyleSheet, Text, View, Image } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { Ionicons } from '@expo/vector-icons';
import { LinearGradient } from 'expo-linear-gradient';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { useAuth } from '../context/AuthContext';
import { PrimaryButton } from '../components/ui';
import { HERO_IMAGE } from '../assets/heroImage';
import { Backdrop } from '../components/Backdrop';
import { SCREEN_BACKGROUNDS } from '../assets/backgrounds';

export const ApprovalPendingScreen: React.FC = () => {
  const { palette, accentHex } = useTheme();
  const { user, signOut, approveSelf } = useAuth();

  return (
    <View style={styles.safe}>
      <Backdrop image={SCREEN_BACKGROUNDS.login} tone="red" />
      <SafeAreaView style={[styles.safe, { backgroundColor: 'transparent' }]}>
      <View style={styles.center}>
        <LinearGradient colors={palette.heroGradient} style={styles.badge}>
          <View style={[styles.emblem, { borderColor: accentHex }]}>
            {HERO_IMAGE ? (
              <Image source={HERO_IMAGE} style={styles.emblemImg} resizeMode="cover" />
            ) : (
              <Ionicons name="hourglass-outline" size={44} color={accentHex} />
            )}
          </View>
        </LinearGradient>

        <Text style={[styles.title, { color: palette.text }]}>Waiting for approval</Text>
        <Text style={[styles.body, { color: palette.textMuted }]}>
          Thanks, {user?.name}. Your request to join the Sinai desk has been sent to your mentor.
          The bot and trading features unlock as soon as you're approved.
        </Text>

        {user?.inviteCode ? (
          <View style={[styles.codeChip, { backgroundColor: palette.surfaceAlt, borderColor: palette.border }]}>
            <Ionicons name="ticket-outline" size={16} color={accentHex} />
            <Text style={[styles.codeText, { color: palette.text }]}>Invite: {user.inviteCode}</Text>
          </View>
        ) : null}

        <View style={styles.statusRow}>
          <View style={[styles.dot, { backgroundColor: palette.red }]} />
          <Text style={[styles.statusText, { color: palette.textMuted }]}>Status: Pending</Text>
        </View>
      </View>

      <View style={styles.footer}>
        <PrimaryButton label="Simulate mentor approval (demo)" onPress={approveSelf} />
        <Text style={[styles.demoNote, { color: palette.textFaint }]}>
          In the live version this unlocks automatically once your mentor taps Approve.
        </Text>
        <Text onPress={signOut} style={[styles.signout, { color: palette.textMuted }]}>
          Log out
        </Text>
      </View>
      </SafeAreaView>
    </View>
  );
};

const styles = StyleSheet.create({
  safe: { flex: 1 },
  center: { flex: 1, alignItems: 'center', justifyContent: 'center', paddingHorizontal: spacing.xl, gap: spacing.md },
  badge: { width: 130, height: 130, borderRadius: 65, alignItems: 'center', justifyContent: 'center', marginBottom: spacing.md },
  emblem: {
    width: 104, height: 104, borderRadius: 52, borderWidth: 2,
    alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(255,255,255,0.05)', overflow: 'hidden',
  },
  emblemImg: { width: '100%', height: '100%' },
  title: { fontSize: 24, fontWeight: '900', textAlign: 'center' },
  body: { fontSize: 15, lineHeight: 22, textAlign: 'center' },
  codeChip: {
    flexDirection: 'row', alignItems: 'center', gap: 8,
    paddingHorizontal: spacing.md, paddingVertical: spacing.sm, borderRadius: radius.pill, borderWidth: 1, marginTop: spacing.sm,
  },
  codeText: { fontWeight: '700', fontSize: 13 },
  statusRow: { flexDirection: 'row', alignItems: 'center', gap: 8, marginTop: spacing.md },
  dot: { width: 8, height: 8, borderRadius: 4 },
  statusText: { fontSize: 13, fontWeight: '700' },
  footer: { padding: spacing.xl, gap: spacing.md },
  demoNote: { fontSize: 12, textAlign: 'center', lineHeight: 17 },
  signout: { fontSize: 14, fontWeight: '700', textAlign: 'center', paddingVertical: spacing.sm },
});
