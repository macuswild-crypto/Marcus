import React, { createContext, useContext, useMemo, useState } from 'react';
import { OPEN_TRADES, RiskMode, Trade } from '../data/mock';

interface BotState {
  running: boolean;
  symbol: string;
  risk: RiskMode;
  trades: Trade[];
  toggleRunning: () => void;
  setSymbol: (s: string) => void;
  setRisk: (r: RiskMode) => void;
  closeTrade: (id: string) => void;
  // derived
  openPnl: number;
  balance: number;
  equity: number;
}

const BotContext = createContext<BotState | undefined>(undefined);

const START_BALANCE = 11875.42;

export const BotProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [running, setRunning] = useState(true);
  const [symbol, setSymbol] = useState('XAUUSD');
  const [risk, setRisk] = useState<RiskMode>('LOW');
  const [trades, setTrades] = useState<Trade[]>(OPEN_TRADES);

  const toggleRunning = () => setRunning((r) => !r);
  const closeTrade = (id: string) => setTrades((list) => list.filter((t) => t.id !== id));

  const openPnl = useMemo(() => trades.reduce((sum, t) => sum + t.pnl, 0), [trades]);
  const balance = START_BALANCE;
  const equity = useMemo(() => balance + openPnl, [openPnl]);

  const value: BotState = {
    running,
    symbol,
    risk,
    trades,
    toggleRunning,
    setSymbol,
    setRisk,
    closeTrade,
    openPnl,
    balance,
    equity,
  };

  return <BotContext.Provider value={value}>{children}</BotContext.Provider>;
};

export const useBot = (): BotState => {
  const ctx = useContext(BotContext);
  if (!ctx) throw new Error('useBot must be used within BotProvider');
  return ctx;
};
