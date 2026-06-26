import React, { createContext, useContext, useEffect, useState } from 'react';
import AsyncStorage from '@react-native-async-storage/async-storage';

export type UserRole = 'MENTOR' | 'MEMBER';
export type UserStatus = 'APPROVED' | 'PENDING';

export interface UserProfile {
  name: string;
  login: string; // MT5 account number
  server: string; // MT5 broker server
  accountType: 'LIVE' | 'DEMO';
  role: UserRole;
  status: UserStatus;
  inviteCode?: string;
}

interface SignInArgs {
  login: string;
  password: string;
  server: string;
  accountType: 'LIVE' | 'DEMO';
  name?: string;
  role: UserRole;
  inviteCode?: string;
}

interface AuthState {
  user: UserProfile | null;
  ready: boolean;
  signIn: (creds: SignInArgs) => Promise<void>;
  signOut: () => void;
  updateProfile: (patch: Partial<UserProfile>) => void;
  approveSelf: () => void; // demo-only: simulates the mentor approving you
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
    // Phase 1 (Option A): front-end only. The password is NEVER persisted here.
    // Mentors are auto-approved. Members start PENDING until the mentor approves
    // them — in the real (Phase 2) backend this approval happens server-side and
    // gates access across every device.
    const profile: UserProfile = {
      name: creds.name?.trim() || `Trader ${creds.login}`,
      login: creds.login,
      server: creds.server,
      accountType: creds.accountType,
      role: creds.role,
      status: creds.role === 'MENTOR' ? 'APPROVED' : 'PENDING',
      inviteCode: creds.inviteCode,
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

  const approveSelf = () => updateProfile({ status: 'APPROVED' });

  return (
    <AuthContext.Provider value={{ user, ready, signIn, signOut, updateProfile, approveSelf }}>
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = (): AuthState => {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used within AuthProvider');
  return ctx;
};
