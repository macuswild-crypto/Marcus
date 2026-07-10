import React, { useState } from 'react';
import {
  KeyboardAvoidingView,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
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
import { Image } from 'react-native';

export const LoginScreen: React.FC = () => {
  const { palette, accentHex } = useTheme();
  const { signIn } = useAuth();

  const [name, setName] = useState('');
  const [login, setLogin] = useState('');
  const [password, setPassword] = useState('');
  const [server, setServer] = useState('');
  const [accountType, setAccountType] = useState<'LIVE' | 'DEMO'>('DEMO');
  const [role, setRole] = useState<'MEMBER' | 'MENTOR'>('MEMBER');
  const [inviteCode, setInviteCode] = useState('');
  const [showPass, setShowPass] = useState(false);
  const [loading, setLoading] = useState(false);

  const valid =
    login.trim().length > 0 &&
    password.length > 0 &&
    server.trim().length > 0 &&
    (role === 'MENTOR' || inviteCode.trim().length > 0);

  const submit = async () => {
    if (!valid) return;
    setLoading(true);
    await new Promise((r) => setTimeout(r, 700)); // simulated link to VPS
    await signIn({
      login: login.trim(),
      password,
      server: server.trim(),
      accountType,
      name,
      role,
      inviteCode: inviteCode.trim() || undefined,
    });
    setLoading(false);
  };

  const inputStyle = [
    styles.input,
    { backgroundColor: palette.surface, color: palette.text, borderColor: palette.border },
  ];

  return (
    <View style={styles.safe}>
      <Backdrop image={SCREEN_BACKGROUNDS.login} tone="blue" />
      <SafeAreaView style={[styles.safe, { backgroundColor: 'transparent' }]}>
        <KeyboardAvoidingView style={styles.flex} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
        <ScrollView contentContainerStyle={styles.scroll} showsVerticalScrollIndicator={false} keyboardShouldPersistTaps="handled">
          {/* Brand */}
          <LinearGradient colors={palette.heroGradient} style={styles.brand}>
            <View style={[styles.emblem, { borderColor: accentHex }]}>
              {HERO_IMAGE ? (
                <Image source={HERO_IMAGE} style={styles.emblemImg} resizeMode="cover" />
              ) : (
                <Ionicons name="sunny" size={44} color={accentHex} />
              )}
            </View>
            <Text style={styles.brandName}>SINAI</Text>
            <Text style={styles.brandTag}>Automated trading, guided.</Text>
          </LinearGradient>

          <Text style={[styles.heading, { color: palette.text }]}>Link your MT5 account</Text>

          {/* Role: member vs mentor */}
          <View style={styles.typeRow}>
            {(['MEMBER', 'MENTOR'] as const).map((r) => {
              const active = role === r;
              return (
                <Pressable
                  key={r}
                  onPress={() => setRole(r)}
                  style={[
                    styles.typeBtn,
                    { backgroundColor: active ? accentHex : palette.surface, borderColor: active ? accentHex : palette.border },
                  ]}
                >
                  <Ionicons
                    name={r === 'MENTOR' ? 'shield-checkmark' : 'person'}
                    size={16}
                    color={active ? '#fff' : palette.textMuted}
                  />
                  <Text style={{ color: active ? '#fff' : palette.textMuted, fontWeight: '800', marginLeft: 6 }}>
                    {r === 'MENTOR' ? 'Mentor' : 'Member'}
                  </Text>
                </Pressable>
              );
            })}
          </View>

          {/* Account type */}
          <View style={styles.typeRow}>
            {(['DEMO', 'LIVE'] as const).map((t) => {
              const active = accountType === t;
              return (
                <Pressable
                  key={t}
                  onPress={() => setAccountType(t)}
                  style={[
                    styles.typeBtn,
                    { backgroundColor: active ? (t === 'LIVE' ? palette.blue : palette.surfaceAlt) : palette.surface, borderColor: active ? (t === 'LIVE' ? palette.blue : accentHex) : palette.border },
                  ]}
                >
                  <Text style={{ color: active && t === 'LIVE' ? '#fff' : active ? accentHex : palette.textMuted, fontWeight: '800' }}>
                    {t === 'LIVE' ? 'Live account' : 'Paper / Demo'}
                  </Text>
                </Pressable>
              );
            })}
          </View>

          {role === 'MEMBER' ? (
            <TextInput
              value={inviteCode}
              onChangeText={setInviteCode}
              placeholder="Invite code from your mentor"
              placeholderTextColor={palette.textFaint}
              autoCapitalize="characters"
              style={inputStyle}
            />
          ) : null}

          <TextInput value={name} onChangeText={setName} placeholder="Display name (optional)" placeholderTextColor={palette.textFaint} style={inputStyle} />
          <TextInput value={login} onChangeText={setLogin} placeholder="MT5 account number" placeholderTextColor={palette.textFaint} keyboardType="number-pad" style={inputStyle} />
          <TextInput value={server} onChangeText={setServer} placeholder="Broker server (e.g. Exness-MT5Real)" placeholderTextColor={palette.textFaint} autoCapitalize="none" style={inputStyle} />
          <View style={styles.passWrap}>
            <TextInput
              value={password}
              onChangeText={setPassword}
              placeholder="MT5 password"
              placeholderTextColor={palette.textFaint}
              secureTextEntry={!showPass}
              autoCapitalize="none"
              style={[inputStyle, { flex: 1, marginBottom: 0 }]}
            />
            <Pressable onPress={() => setShowPass((s) => !s)} style={styles.eye} hitSlop={10}>
              <Ionicons name={showPass ? 'eye-off' : 'eye'} size={20} color={palette.textMuted} />
            </Pressable>
          </View>

          <PrimaryButton label="Connect account" onPress={submit} disabled={!valid} loading={loading} style={{ marginTop: spacing.lg }} />

          <View style={styles.secNote}>
            <Ionicons name="shield-checkmark" size={14} color={palette.textFaint} />
            <Text style={[styles.secText, { color: palette.textFaint }]}>
              Encrypted and unique to your account. Credentials are used only to connect your bot on the VPS.
            </Text>
          </View>
        </ScrollView>
        </KeyboardAvoidingView>
      </SafeAreaView>
    </View>
  );
};

const styles = StyleSheet.create({
  safe: { flex: 1 },
  flex: { flex: 1 },
  scroll: { padding: spacing.lg, paddingBottom: spacing.xxl },
  brand: { alignItems: 'center', borderRadius: radius.xl, paddingVertical: spacing.xl, marginBottom: spacing.xl },
  emblem: {
    width: 88, height: 88, borderRadius: 44, borderWidth: 2,
    alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(255,255,255,0.05)', overflow: 'hidden',
  },
  emblemImg: { width: '100%', height: '100%' },
  brandName: { color: '#fff', fontSize: 26, fontWeight: '900', letterSpacing: 4, marginTop: spacing.md },
  brandTag: { color: 'rgba(255,255,255,0.7)', fontSize: 13, fontWeight: '600', marginTop: 4 },
  heading: { fontSize: 20, fontWeight: '900', marginBottom: spacing.lg },
  typeRow: { flexDirection: 'row', gap: spacing.md, marginBottom: spacing.md },
  typeBtn: { flex: 1, height: 48, borderRadius: radius.md, borderWidth: 1, flexDirection: 'row', alignItems: 'center', justifyContent: 'center' },
  input: { height: 54, borderRadius: radius.md, borderWidth: 1, paddingHorizontal: spacing.lg, fontSize: 15, fontWeight: '600', marginBottom: spacing.md },
  passWrap: { flexDirection: 'row', alignItems: 'center', position: 'relative' },
  eye: { position: 'absolute', right: spacing.lg },
  secNote: { flexDirection: 'row', gap: 8, marginTop: spacing.lg, alignItems: 'flex-start' },
  secText: { flex: 1, fontSize: 12, lineHeight: 18 },
});
