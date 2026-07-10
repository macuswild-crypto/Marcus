import React from 'react';
import { ActivityIndicator, View } from 'react-native';
import { StatusBar } from 'expo-status-bar';
import { NavigationContainer, DefaultTheme, DarkTheme } from '@react-navigation/native';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { ThemeProvider, useTheme } from './src/theme/ThemeContext';
import { AuthProvider, useAuth } from './src/context/AuthContext';
import { BotProvider } from './src/context/BotContext';
import { MentorProvider } from './src/context/MentorContext';
import { Tabs } from './src/navigation/Tabs';
import { LoginScreen } from './src/screens/LoginScreen';
import { ApprovalPendingScreen } from './src/screens/ApprovalPendingScreen';

const Root: React.FC = () => {
  const { palette, isDark } = useTheme();
  const { user, ready } = useAuth();

  if (!ready) {
    return (
      <View style={{ flex: 1, backgroundColor: palette.bg, alignItems: 'center', justifyContent: 'center' }}>
        <ActivityIndicator color={palette.blue} size="large" />
      </View>
    );
  }

  const navTheme = {
    ...(isDark ? DarkTheme : DefaultTheme),
    colors: {
      ...(isDark ? DarkTheme : DefaultTheme).colors,
      background: palette.bg,
      card: palette.bgElevated,
      text: palette.text,
      border: palette.border,
      primary: palette.blue,
    },
  };

  const pendingApproval = user && user.role === 'MEMBER' && user.status === 'PENDING';

  return (
    <NavigationContainer theme={navTheme}>
      <StatusBar style={isDark ? 'light' : 'dark'} />
      {!user ? (
        <LoginScreen />
      ) : pendingApproval ? (
        <MentorProvider>
          <ApprovalPendingScreen />
        </MentorProvider>
      ) : (
        <MentorProvider>
          <BotProvider>
            <Tabs />
          </BotProvider>
        </MentorProvider>
      )}
    </NavigationContainer>
  );
};

export default function App() {
  return (
    <SafeAreaProvider>
      <ThemeProvider>
        <AuthProvider>
          <Root />
        </AuthProvider>
      </ThemeProvider>
    </SafeAreaProvider>
  );
}
