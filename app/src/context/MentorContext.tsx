import React, { createContext, useContext, useMemo, useState } from 'react';

export type MemberStatus = 'PENDING' | 'APPROVED' | 'REJECTED';

export interface Member {
  id: string;
  name: string;
  login: string;
  accountType: 'LIVE' | 'DEMO';
  status: MemberStatus;
  requestedAt: string;
}

interface MentorState {
  members: Member[];
  inviteCode: string;
  pendingCount: number;
  generateInvite: () => string;
  approve: (id: string) => void;
  reject: (id: string) => void;
}

const MentorContext = createContext<MentorState | undefined>(undefined);

const makeCode = () =>
  'SINAI-' +
  Math.random().toString(36).slice(2, 6).toUpperCase() +
  '-' +
  Math.random().toString(36).slice(2, 6).toUpperCase();

const SEED: Member[] = [
  { id: 'u1', name: 'Daniel M.', login: '50231144', accountType: 'LIVE', status: 'PENDING', requestedAt: 'Today 09:12' },
  { id: 'u2', name: 'Grace K.', login: '50231180', accountType: 'DEMO', status: 'PENDING', requestedAt: 'Today 10:48' },
  { id: 'u3', name: 'Samuel T.', login: '50230991', accountType: 'LIVE', status: 'APPROVED', requestedAt: 'Yesterday' },
  { id: 'u4', name: 'Ruth A.', login: '50231210', accountType: 'LIVE', status: 'APPROVED', requestedAt: 'Mon' },
];

export const MentorProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [members, setMembers] = useState<Member[]>(SEED);
  const [inviteCode, setInviteCode] = useState<string>(makeCode());

  const generateInvite = () => {
    const code = makeCode();
    setInviteCode(code);
    return code;
  };

  const approve = (id: string) =>
    setMembers((list) => list.map((m) => (m.id === id ? { ...m, status: 'APPROVED' } : m)));
  const reject = (id: string) =>
    setMembers((list) => list.map((m) => (m.id === id ? { ...m, status: 'REJECTED' } : m)));

  const pendingCount = useMemo(() => members.filter((m) => m.status === 'PENDING').length, [members]);

  return (
    <MentorContext.Provider value={{ members, inviteCode, pendingCount, generateInvite, approve, reject }}>
      {children}
    </MentorContext.Provider>
  );
};

export const useMentor = (): MentorState => {
  const ctx = useContext(MentorContext);
  if (!ctx) throw new Error('useMentor must be used within MentorProvider');
  return ctx;
};
