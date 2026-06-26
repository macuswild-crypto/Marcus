import React from 'react';
import { Modal, Pressable, ScrollView, Share, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { useMentor, Member } from '../context/MentorContext';

export const InvitationsModal: React.FC<{ visible: boolean; onClose: () => void }> = ({
  visible,
  onClose,
}) => {
  const { palette, accentHex } = useTheme();
  const { members, inviteCode, generateInvite, approve, reject, pendingCount } = useMentor();

  const pending = members.filter((m) => m.status === 'PENDING');
  const approved = members.filter((m) => m.status === 'APPROVED');

  const shareCode = async () => {
    try {
      await Share.share({ message: `Join my Sinai trading desk. Use invite code: ${inviteCode}` });
    } catch {
      // user dismissed
    }
  };

  return (
    <Modal visible={visible} animationType="slide" onRequestClose={onClose} presentationStyle="fullScreen">
      <View style={[styles.container, { backgroundColor: palette.bg }]}>
        <View style={styles.header}>
          <Text style={[styles.title, { color: palette.text }]}>Invitations</Text>
          <Pressable onPress={onClose} hitSlop={10}>
            <Ionicons name="close" size={26} color={palette.text} />
          </Pressable>
        </View>

        <ScrollView contentContainerStyle={styles.body} showsVerticalScrollIndicator={false}>
          {/* Invite code */}
          <View style={[styles.codeCard, { backgroundColor: palette.surface, borderColor: accentHex }]}>
            <Text style={[styles.codeLabel, { color: palette.textMuted }]}>YOUR INVITE CODE</Text>
            <Text style={[styles.code, { color: palette.text }]}>{inviteCode}</Text>
            <View style={styles.codeBtns}>
              <Pressable
                onPress={shareCode}
                style={[styles.codeBtn, { backgroundColor: accentHex }]}
              >
                <Ionicons name="share-social" size={18} color="#fff" />
                <Text style={styles.codeBtnText}>Share invite</Text>
              </Pressable>
              <Pressable
                onPress={generateInvite}
                style={[styles.codeBtn, { backgroundColor: palette.surfaceAlt, borderColor: palette.border, borderWidth: 1 }]}
              >
                <Ionicons name="refresh" size={18} color={palette.text} />
                <Text style={[styles.codeBtnText, { color: palette.text }]}>New code</Text>
              </Pressable>
            </View>
          </View>

          {/* Pending approvals */}
          <View style={styles.sectionRow}>
            <Text style={[styles.section, { color: palette.text }]}>Pending approval</Text>
            <View style={[styles.badge, { backgroundColor: pendingCount ? palette.redSoft : palette.surfaceAlt }]}>
              <Text style={{ color: pendingCount ? palette.red : palette.textMuted, fontWeight: '800', fontSize: 12 }}>
                {pendingCount}
              </Text>
            </View>
          </View>

          {pending.length === 0 ? (
            <Text style={[styles.empty, { color: palette.textFaint }]}>No one waiting right now.</Text>
          ) : (
            pending.map((m) => (
              <MemberRow
                key={m.id}
                member={m}
                actions={
                  <View style={styles.actions}>
                    <Pressable onPress={() => approve(m.id)} style={[styles.act, { backgroundColor: palette.blue }]}>
                      <Ionicons name="checkmark" size={20} color="#fff" />
                    </Pressable>
                    <Pressable onPress={() => reject(m.id)} style={[styles.act, { backgroundColor: palette.redSoft }]}>
                      <Ionicons name="close" size={20} color={palette.red} />
                    </Pressable>
                  </View>
                }
              />
            ))
          )}

          {/* Approved members */}
          <Text style={[styles.section, { color: palette.text, marginTop: spacing.xl }]}>
            Active members ({approved.length})
          </Text>
          {approved.map((m) => (
            <MemberRow
              key={m.id}
              member={m}
              actions={
                <View style={[styles.activeTag, { backgroundColor: palette.blueSoft }]}>
                  <Text style={{ color: palette.blue, fontWeight: '800', fontSize: 11 }}>ACTIVE</Text>
                </View>
              }
            />
          ))}
        </ScrollView>
      </View>
    </Modal>
  );
};

const MemberRow: React.FC<{ member: Member; actions: React.ReactNode }> = ({ member, actions }) => {
  const { palette } = useTheme();
  const initials = member.name.split(' ').map((w) => w[0]).slice(0, 2).join('').toUpperCase();
  return (
    <View style={[styles.row, { backgroundColor: palette.surface, borderColor: palette.border }]}>
      <View style={[styles.avatar, { backgroundColor: palette.surfaceAlt }]}>
        <Text style={{ color: palette.text, fontWeight: '800' }}>{initials}</Text>
      </View>
      <View style={{ flex: 1 }}>
        <Text style={[styles.name, { color: palette.text }]}>{member.name}</Text>
        <Text style={[styles.meta, { color: palette.textMuted }]}>
          #{member.login} · {member.accountType} · {member.requestedAt}
        </Text>
      </View>
      {actions}
    </View>
  );
};

const styles = StyleSheet.create({
  container: { flex: 1, paddingTop: spacing.xxl },
  header: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: spacing.lg,
    paddingVertical: spacing.md,
  },
  title: { fontSize: 24, fontWeight: '900' },
  body: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xxl },
  codeCard: { borderRadius: radius.lg, borderWidth: 1.5, padding: spacing.lg, marginBottom: spacing.md },
  codeLabel: { fontSize: 11, fontWeight: '800', letterSpacing: 1 },
  code: { fontSize: 24, fontWeight: '900', letterSpacing: 2, marginVertical: spacing.sm },
  codeBtns: { flexDirection: 'row', gap: spacing.md, marginTop: spacing.sm },
  codeBtn: {
    flex: 1,
    height: 46,
    borderRadius: radius.md,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: 8,
  },
  codeBtnText: { color: '#fff', fontWeight: '800', fontSize: 14 },
  sectionRow: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, marginTop: spacing.sm },
  section: { fontSize: 17, fontWeight: '800' },
  badge: { minWidth: 26, height: 26, borderRadius: 13, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 8 },
  empty: { fontSize: 14, paddingVertical: spacing.md },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: spacing.md,
    borderRadius: radius.md,
    borderWidth: 1,
    padding: spacing.md,
  },
  avatar: { width: 44, height: 44, borderRadius: 22, alignItems: 'center', justifyContent: 'center' },
  name: { fontSize: 16, fontWeight: '800' },
  meta: { fontSize: 12, fontWeight: '600', marginTop: 2 },
  actions: { flexDirection: 'row', gap: spacing.sm },
  act: { width: 42, height: 42, borderRadius: 21, alignItems: 'center', justifyContent: 'center' },
  activeTag: { paddingHorizontal: 10, paddingVertical: 5, borderRadius: radius.pill },
});
