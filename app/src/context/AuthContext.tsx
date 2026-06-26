import React, { createContext, useContext, useEffect, useState } from 'react';
import AsyncStorage from '@react-native-async-storage/async-storage';

export interface UserProfile {
  name: string;
  login: string; // MT5 account number
  server: string; // MT5 broker server
  accountType: 'LIVE' | 'DEMO';
}

interface AuthState {
  user: UserProfile | null;
  ready: boolean;
  signIn: (creds: { login: string; password: string; server: string; accountType: 'LIVE' | 'DEMO'; name?: string }) => Promise<void>;
  signOut: () => void;
  updateProfile: (patch: Partial<UserProfile>) => void;
}

const AuthContext = createContext<AuthState | undefined>(undefined);
const STORAGE_KEY = '@sinai_user';

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [user, setUser] = useState<UserProfile | null>(null);
  const [ready, setReady] = useState(false);

  useEffect(() => {
    (async () => {
      try {
        const raw = await AsyncStorage.getItem(STORAGE_KEY);
        if (raw) setUser(JSON.parse(raw));
      } catch {
        // ignore
      } finally {
        setReady(true);
      }
    })();
  }, []);

  const persist = (u: UserProfile | null) => {
    if (u) AsyncStorage.setItem(STORAGE_KEY, JSON.stringify(u)).catch(() => {});
    else AsyncStorage.removeItem(STORAGE_KEY).catch(() => {});
  };

  const signIn: AuthState['signIn'] = async (creds) => {
    // Phase 1: front-end only. The password is NEVER persisted on device here.
    // In production this call hits the backend, which securely stores the
    // encrypted MT5 credentials on the VPS and returns a session token.
    const profile: UserProfile = {
      name: creds.name?.trim() || `Trader ${creds.login}`,
      login: creds.login,
      server: creds.server,
      accountType: creds.accountType,
    };
    setUser(profile);
    persist(profile);
  };

  const signOut = () => {
    setUser(null);
    persist(null);
  };

  const updateProfile = (patch: Partial<UserProfile>) => {
    setUser((prev) => {
      if (!prev) return prev;
      const next = { ...prev, ...patch };
      persist(next);
      return next;
    });
  };

  return (
    <AuthContext.Provider value={{ user, ready, signIn, signOut, updateProfile }}>
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = (): AuthState => {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used within AuthProvider');
  return ctx;
};
