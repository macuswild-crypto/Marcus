import React, { useState } from 'react';
import { Modal, Pressable, StyleSheet, Switch, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { useAuth } from '../context/AuthContext';
import { useMentor } from '../context/MentorContext';
import { InvitationsModal } from './InvitationsModal';

export const SettingsSheet: React.FC<{ visible: boolean; onClose: () => void }> = ({
  visible,
  onClose,
}) => {
  const { palette, isDark, toggleMode, accent, setAccent, accentHex } = useTheme();
  const { signOut, user } = useAuth();
  const { pendingCount } = useMentor();
  const [invitesOpen, setInvitesOpen] = useState(false);
  const isMentor = user?.role === 'MENTOR';

  return (
    <>
    <Modal visible={visible} transparent animationType="fade" onRequestClose={onClose}>
      <Pressable style={styles.backdrop} onPress={onClose}>
        <Pressable
          style={[styles.sheet, { backgroundColor: palette.bgElevated, borderColor: palette.border }]}
          onPress={(e) => e.stopPropagation()}
        >
          <View style={styles.handle} />
          <Text style={[styles.heading, { color: palette.text }]}>Settings</Text>

          {/* Appearance */}
          <Text style={[styles.group, { color: palette.textMuted }]}>APPEARANCE</Text>
          <View style={[styles.row, { borderColor: palette.border }]}>
            <View style={styles.rowLeft}>
              <Ionicons name={isDark ? 'moon' : 'sunny'} size={20} color={accentHex} />
              <Text style={[styles.rowLabel, { color: palette.text }]}>Dark mode</Text>
            </View>
            <Switch
              value={isDark}
              onValueChange={toggleMode}
              trackColor={{ true: accentHex, false: palette.border }}
              thumbColor="#fff"
            />
          </View>

          {/* Accent color */}
          <Text style={[styles.group, { color: palette.textMuted }]}>ACCENT COLOR</Text>
          <View style={styles.accentRow}>
            <AccentDot color={palette.blue} active={accent === 'blue'} onPress={() => setAccent('blue')} label="Blue" />
            <AccentDot color={palette.red} active={accent === 'red'} onPress={() => setAccent('red')} label="Red" />
          </View>

          {/* Mentor panel (mentors only) */}
          {isMentor ? (
            <>
              <Text style={[styles.group, { color: palette.textMuted }]}>MENTOR</Text>
              <Pressable
                onPress={() => setInvitesOpen(true)}
                style={({ pressed }) => [styles.mentorRow, { borderColor: palette.border, opacity: pressed ? 0.8 : 1 }]}
              >
                <View style={styles.rowLeft}>
                  <Ionicons name="people" size={20} color={accentHex} />
                  <Text style={[styles.rowLabel, { color: palette.text }]}>Invitations & approvals</Text>
                </View>
                <View style={styles.mentorRight}>
                  {pendingCount > 0 ? (
                    <View style={[styles.countBadge, { backgroundColor: palette.red }]}>
                      <Text style={styles.countText}>{pendingCount}</Text>
                    </View>
                  ) : null}
                  <Ionicons name="chevron-forward" size={18} color={palette.textMuted} />
                </View>
              </Pressable>
            </>
          ) : null}

          {/* Logout */}
          <Pressable
            onPress={() => {
              onClose();
              signOut();
            }}
            style={({ pressed }) => [
              styles.logout,
              { backgroundColor: palette.redSoft, opacity: pressed ? 0.8 : 1 },
            ]}
          >
            <Ionicons name="log-out-outline" size={20} color={palette.red} />
            <Text style={[styles.logoutText, { color: palette.red }]}>Log out</Text>
          </Pressable>
        </Pressable>
      </Pressable>
    </Modal>
    <InvitationsModal visible={invitesOpen} onClose={() => setInvitesOpen(false)} />
    </>
  );
};

const AccentDot: React.FC<{ color: string; active: boolean; onPress: () => void; label: string }> = ({
  color,
  active,
  onPress,
  label,
}) => {
  const { palette } = useTheme();
  return (
    <Pressable onPress={onPress} style={styles.accentItem}>
      <View
        style={[
          styles.accentDot,
          { backgroundColor: color, borderColor: active ? palette.text : 'transparent' },
        ]}
      >
        {active ? <Ionicons name="checkmark" size={18} color="#fff" /> : null}
      </View>
      <Text style={[styles.accentLabel, { color: palette.textMuted }]}>{label}</Text>
    </Pressable>
  );
};

const styles = StyleSheet.create({
  backdrop: { flex: 1, backgroundColor: 'rgba(0,0,0,0.6)', justifyContent: 'flex-end' },
  sheet: {
    borderTopLeftRadius: radius.xl,
    borderTopRightRadius: radius.xl,
    borderWidth: 1,
    padding: spacing.xl,
    paddingBottom: spacing.xxl,
  },
  handle: {
    width: 44,
    height: 5,
    borderRadius: 3,
    backgroundColor: 'rgba(255,255,255,0.25)',
    alignSelf: 'center',
    marginBottom: spacing.lg,
  },
  heading: { fontSize: 22, fontWeight: '900', marginBottom: spacing.lg },
  group: { fontSize: 11, fontWeight: '800', letterSpacing: 1, marginBottom: spacing.sm, marginTop: spacing.sm },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingVertical: spacing.md,
    borderBottomWidth: StyleSheet.hairlineWidth,
  },
  rowLeft: { flexDirection: 'row', alignItems: 'center', gap: spacing.md },
  rowLabel: { fontSize: 16, fontWeight: '600' },
  accentRow: { flexDirection: 'row', gap: spacing.xl, marginBottom: spacing.lg },
  accentItem: { alignItems: 'center', gap: 6 },
  accentDot: {
    width: 46,
    height: 46,
    borderRadius: 23,
    alignItems: 'center',
    justifyContent: 'center',
    borderWidth: 3,
  },
  accentLabel: { fontSize: 12, fontWeight: '700' },
  logout: {
    marginTop: spacing.xl,
    height: 52,
    borderRadius: radius.md,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: spacing.sm,
  },
  logoutText: { fontSize: 16, fontWeight: '800' },
  mentorRow: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingVertical: spacing.md,
    paddingHorizontal: spacing.md,
    borderRadius: radius.md,
    borderWidth: 1,
  },
  mentorRight: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm },
  countBadge: { minWidth: 22, height: 22, borderRadius: 11, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 6 },
  countText: { color: '#fff', fontWeight: '800', fontSize: 12 },
});
