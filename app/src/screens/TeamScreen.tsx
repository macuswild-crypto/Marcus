import React, { useRef, useState } from 'react';
import {
  FlatList,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { Screen } from '../components/Screen';
import { useTheme } from '../theme/ThemeContext';
import { radius, spacing } from '../theme/colors';
import { ChatMessage, TEAM_MESSAGES } from '../data/mock';
import { SCREEN_BACKGROUNDS } from '../assets/backgrounds';

export const TeamScreen: React.FC = () => {
  const { palette, accentHex } = useTheme();
  const [messages, setMessages] = useState<ChatMessage[]>(TEAM_MESSAGES);
  const [draft, setDraft] = useState('');
  const listRef = useRef<FlatList<ChatMessage>>(null);

  const send = () => {
    const text = draft.trim();
    if (!text) return;
    const msg: ChatMessage = {
      id: `m${Date.now()}`,
      author: 'You',
      initials: 'Y',
      text,
      time: new Date().toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit', hour12: false }),
      mine: true,
    };
    setMessages((prev) => [...prev, msg]);
    setDraft('');
    setTimeout(() => listRef.current?.scrollToEnd({ animated: true }), 50);
  };

  const renderItem = ({ item }: { item: ChatMessage }) => {
    if (item.mine) {
      return (
        <View style={[styles.bubbleRow, { justifyContent: 'flex-end' }]}>
          <View style={[styles.bubble, styles.bubbleMine, { backgroundColor: accentHex }]}>
            <Text style={styles.bubbleTextMine}>{item.text}</Text>
            <Text style={styles.timeMine}>{item.time}</Text>
          </View>
        </View>
      );
    }
    return (
      <View style={[styles.bubbleRow, { justifyContent: 'flex-start' }]}>
        <View
          style={[
            styles.avatar,
            { backgroundColor: item.isAdmin ? accentHex : palette.surfaceAlt, borderColor: palette.border },
          ]}
        >
          <Text style={[styles.avatarText, { color: item.isAdmin ? '#fff' : palette.text }]}>
            {item.initials}
          </Text>
        </View>
        <View style={[styles.bubble, styles.bubbleTheirs, { backgroundColor: palette.surface, borderColor: palette.border }]}>
          <View style={styles.authorRow}>
            <Text style={[styles.author, { color: item.isAdmin ? accentHex : palette.text }]}>{item.author}</Text>
            {item.isAdmin ? (
              <View style={[styles.adminTag, { backgroundColor: palette.blueSoft }]}>
                <Text style={[styles.adminText, { color: accentHex }]}>ADMIN</Text>
              </View>
            ) : null}
          </View>
          <Text style={[styles.bubbleText, { color: palette.text }]}>{item.text}</Text>
          <Text style={[styles.time, { color: palette.textFaint }]}>{item.time}</Text>
        </View>
      </View>
    );
  };

  return (
    <Screen title="Team" subtitle="SINAI DESK" scroll={false} tone="neutral" background={SCREEN_BACKGROUNDS.team}>
      <KeyboardAvoidingView
        style={styles.flex}
        behavior={Platform.OS === 'ios' ? 'padding' : undefined}
        keyboardVerticalOffset={90}
      >
        <FlatList
          ref={listRef}
          data={messages}
          keyExtractor={(m) => m.id}
          renderItem={renderItem}
          contentContainerStyle={styles.list}
          showsVerticalScrollIndicator={false}
          onContentSizeChange={() => listRef.current?.scrollToEnd({ animated: false })}
        />
        <View style={[styles.composer, { backgroundColor: palette.bgElevated, borderTopColor: palette.border }]}>
          <TextInput
            value={draft}
            onChangeText={setDraft}
            placeholder="Message the team…"
            placeholderTextColor={palette.textFaint}
            style={[styles.input, { backgroundColor: palette.surfaceAlt, color: palette.text, borderColor: palette.border }]}
            multiline
          />
          <Pressable
            onPress={send}
            style={({ pressed }) => [styles.sendBtn, { backgroundColor: accentHex, opacity: pressed ? 0.85 : 1 }]}
          >
            <Ionicons name="send" size={20} color="#fff" />
          </Pressable>
        </View>
      </KeyboardAvoidingView>
    </Screen>
  );
};

const styles = StyleSheet.create({
  flex: { flex: 1 },
  list: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.lg },
  bubbleRow: { flexDirection: 'row', alignItems: 'flex-end', gap: spacing.sm },
  avatar: {
    width: 34,
    height: 34,
    borderRadius: 17,
    alignItems: 'center',
    justifyContent: 'center',
    borderWidth: 1,
  },
  avatarText: { fontWeight: '800', fontSize: 13 },
  bubble: { maxWidth: '78%', borderRadius: radius.lg, paddingHorizontal: spacing.md, paddingVertical: spacing.sm },
  bubbleTheirs: { borderWidth: 1, borderTopLeftRadius: 4 },
  bubbleMine: { borderTopRightRadius: 4 },
  authorRow: { flexDirection: 'row', alignItems: 'center', gap: 6, marginBottom: 2 },
  author: { fontWeight: '800', fontSize: 13 },
  adminTag: { paddingHorizontal: 6, paddingVertical: 1, borderRadius: 5 },
  adminText: { fontSize: 9, fontWeight: '800', letterSpacing: 0.5 },
  bubbleText: { fontSize: 15, lineHeight: 20 },
  bubbleTextMine: { fontSize: 15, lineHeight: 20, color: '#fff' },
  time: { fontSize: 10, fontWeight: '600', marginTop: 3, alignSelf: 'flex-end' },
  timeMine: { fontSize: 10, fontWeight: '600', marginTop: 3, alignSelf: 'flex-end', color: 'rgba(255,255,255,0.8)' },
  composer: {
    flexDirection: 'row',
    alignItems: 'flex-end',
    gap: spacing.sm,
    padding: spacing.md,
    borderTopWidth: StyleSheet.hairlineWidth,
  },
  input: {
    flex: 1,
    minHeight: 46,
    maxHeight: 120,
    borderRadius: radius.lg,
    borderWidth: 1,
    paddingHorizontal: spacing.md,
    paddingTop: 12,
    paddingBottom: 12,
    fontSize: 15,
  },
  sendBtn: { width: 46, height: 46, borderRadius: 23, alignItems: 'center', justifyContent: 'center' },
});
