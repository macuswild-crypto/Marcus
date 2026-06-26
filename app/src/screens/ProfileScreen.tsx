import React, { useState } from 'react';
import { Pressable, StyleSheet, Text, TextInput, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { Screen } from '../components/Screen';
import { Card, SectionTitle } from '../components/ui';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { useAuth } from '../context/AuthContext';
import { SCREEN_BACKGROUNDS } from '../assets/backgrounds';

const Field: React.FC<{ icon: any; label: string; value: string; mono?: boolean }> = ({
  icon,
  label,
  value,
  mono,
}) => {
  const { palette, accentHex } = useTheme();
  return (
    <View style={[styles.field, { borderBottomColor: palette.border }]}>
      <View style={[styles.fieldIcon, { backgroundColor: palette.surfaceAlt }]}>
        <Ionicons name={icon} size={18} color={accentHex} />
      </View>
      <View style={{ flex: 1 }}>
        <Text style={[styles.fieldLabel, { color: palette.textMuted }]}>{label}</Text>
        <Text style={[styles.fieldValue, { color: palette.text }, mono && { letterSpacing: 1 }]}>{value}</Text>
      </View>
    </View>
  );
};

export const ProfileScreen: React.FC = () => {
  const { palette, accentHex } = useTheme();
  const { user, updateProfile, signOut } = useAuth();
  const [editing, setEditing] = useState(false);
  const [name, setName] = useState(user?.name ?? '');

  const initials = (user?.name ?? 'T')
    .split(' ')
    .map((w) => w[0])
    .slice(0, 2)
    .join('')
    .toUpperCase();

  const saveName = () => {
    updateProfile({ name: name.trim() || user?.name });
    setEditing(false);
  };

  return (
    <Screen title="Profile" subtitle="ACCOUNT & CREDENTIALS" showMenu={false} tone="red" background={SCREEN_BACKGROUNDS.profile}>
      {/* IDENTITY */}
      <Card gradient style={{ alignItems: 'center' }}>
        <View style={[styles.avatar, { borderColor: accentHex }]}>
          <Text style={[styles.avatarText, { color: palette.text }]}>{initials}</Text>
        </View>
        {editing ? (
          <View style={styles.editRow}>
            <TextInput
              value={name}
              onChangeText={setName}
              style={[styles.nameInput, { color: palette.text, borderColor: palette.border, backgroundColor: palette.surfaceAlt }]}
              placeholder="Your name"
              placeholderTextColor={palette.textFaint}
              autoFocus
            />
            <Pressable onPress={saveName} style={[styles.saveBtn, { backgroundColor: accentHex }]}>
              <Ionicons name="checkmark" size={20} color="#fff" />
            </Pressable>
          </View>
        ) : (
          <Pressable style={styles.nameRow} onPress={() => setEditing(true)}>
            <Text style={[styles.name, { color: palette.text }]}>{user?.name}</Text>
            <Ionicons name="pencil" size={15} color={palette.textMuted} />
          </Pressable>
        )}
        <View style={[styles.typeBadge, { backgroundColor: user?.accountType === 'LIVE' ? palette.blueSoft : palette.redSoft }]}>
          <Text style={{ color: user?.accountType === 'LIVE' ? palette.blue : palette.red, fontWeight: '800', fontSize: 12 }}>
            {user?.accountType ?? 'DEMO'} ACCOUNT
          </Text>
        </View>
      </Card>

      {/* TRADING CREDENTIALS */}
      <View>
        <SectionTitle title="MT5 credentials" />
        <Card padded={false} style={{ paddingHorizontal: spacing.lg }}>
          <Field icon="person-circle-outline" label="Account login" value={user?.login ?? '—'} mono />
          <Field icon="server-outline" label="Broker server" value={user?.server ?? '—'} />
          <Field icon="lock-closed-outline" label="Password" value="••••••••••" mono />
        </Card>
      </View>

      {/* VPS */}
      <View>
        <SectionTitle title="VPS connection" />
        <Card>
          <View style={styles.vpsRow}>
            <View style={[styles.vpsDot, { backgroundColor: palette.profit }]} />
            <Text style={[styles.vpsText, { color: palette.text }]}>Connected · EA running 24/7</Text>
          </View>
          <Text style={[styles.vpsSub, { color: palette.textMuted }]}>
            Your EA_Sinai bot is hosted on a secure VPS so it keeps trading even when your phone is off.
          </Text>
        </Card>
      </View>

      <Text style={[styles.secNote, { color: palette.textFaint }]}>
        <Ionicons name="shield-checkmark" size={12} color={palette.textFaint} /> Your MT5 password is never
        stored on this device. It is sent once over an encrypted connection to link your account.
      </Text>

      <Pressable
        onPress={signOut}
        style={({ pressed }) => [styles.logout, { backgroundColor: palette.redSoft, opacity: pressed ? 0.85 : 1 }]}
      >
        <Ionicons name="log-out-outline" size={20} color={palette.red} />
        <Text style={[styles.logoutText, { color: palette.red }]}>Log out</Text>
      </Pressable>
    </Screen>
  );
};

const styles = StyleSheet.create({
  avatar: {
    width: 90,
    height: 90,
    borderRadius: 45,
    borderWidth: 3,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: 'rgba(255,255,255,0.05)',
  },
  avatarText: { fontSize: 32, fontWeight: '900' },
  nameRow: { flexDirection: 'row', alignItems: 'center', gap: 8, marginTop: spacing.md },
  name: { fontSize: 22, fontWeight: '900' },
  editRow: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, marginTop: spacing.md, width: '100%' },
  nameInput: { flex: 1, height: 46, borderRadius: radius.md, borderWidth: 1, paddingHorizontal: spacing.md, fontSize: 16, fontWeight: '700' },
  saveBtn: { width: 46, height: 46, borderRadius: radius.md, alignItems: 'center', justifyContent: 'center' },
  typeBadge: { marginTop: spacing.md, paddingHorizontal: 14, paddingVertical: 6, borderRadius: radius.pill },
  field: { flexDirection: 'row', alignItems: 'center', gap: spacing.md, paddingVertical: spacing.md, borderBottomWidth: StyleSheet.hairlineWidth },
  fieldIcon: { width: 38, height: 38, borderRadius: 19, alignItems: 'center', justifyContent: 'center' },
  fieldLabel: { fontSize: 12, fontWeight: '600' },
  fieldValue: { fontSize: 16, fontWeight: '700', marginTop: 2 },
  vpsRow: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm },
  vpsDot: { width: 10, height: 10, borderRadius: 5 },
  vpsText: { fontSize: 15, fontWeight: '700' },
  vpsSub: { fontSize: 13, lineHeight: 19, marginTop: spacing.sm },
  secNote: { fontSize: 12, lineHeight: 18, textAlign: 'center', paddingHorizontal: spacing.sm },
  logout: { height: 54, borderRadius: radius.md, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: spacing.sm },
  logoutText: { fontSize: 16, fontWeight: '800' },
});
