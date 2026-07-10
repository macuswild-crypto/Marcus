// Mock data for Phase 1 (UI only). In later phases this is replaced by live
// data from the backend that bridges to the MT5 EA running on the VPS.

export type RiskMode = 'LOW' | 'MEDIUM' | 'HIGH' | 'EDEN';

export interface SymbolOption {
  symbol: string; // broker / MT5 symbol the bot trades
  label: string; // friendly name
  tv: string; // TradingView symbol for the chart widget
}

export interface Trade {
  id: string;
  symbol: string;
  side: 'BUY' | 'SELL';
  lots: number;
  entry: number;
  current: number;
  pnl: number; // account currency
  openedAt: string;
}

export interface ScannerHit {
  symbol: string;
  signal: 'BUY' | 'SELL';
  adx: number;
  strength: number; // 0..100 confidence-style score
  timeframe: string;
}

export interface ChatMessage {
  id: string;
  author: string;
  initials: string;
  text: string;
  time: string;
  mine: boolean;
  isAdmin?: boolean;
}

export interface EquityPoint {
  label: string;
  value: number;
}

export const SYMBOLS: SymbolOption[] = [
  { symbol: 'XAUUSD', label: 'Gold', tv: 'TVC:GOLD' },
  { symbol: 'XAGUSD', label: 'Silver', tv: 'TVC:SILVER' },
  { symbol: 'BTCUSD', label: 'Bitcoin', tv: 'BITSTAMP:BTCUSD' },
  { symbol: 'US30', label: 'US30 · Dow Jones', tv: 'TVC:DJI' },
  { symbol: 'US100', label: 'US100 · Nasdaq', tv: 'TVC:NDX' },
  { symbol: 'US500', label: 'US500 · S&P 500', tv: 'TVC:SPX' },
  { symbol: 'GER40', label: 'Germany 40 · DAX', tv: 'XETR:DAX' },
];

export const RISK_INFO: Record<RiskMode, { label: string; detail: string }> = {
  LOW: { label: 'Low', detail: '7% base risk' },
  MEDIUM: { label: 'Medium', detail: '7% + 50% lot' },
  HIGH: { label: 'High', detail: '7% + 100% lot' },
  EDEN: { label: 'Eden', detail: 'Maximum exposure' },
};

export const OPEN_TRADES: Trade[] = [
  {
    id: 't1',
    symbol: 'XAUUSD',
    side: 'BUY',
    lots: 0.45,
    entry: 2338.12,
    current: 2345.7,
    pnl: 341.1,
    openedAt: '09:42',
  },
  {
    id: 't2',
    symbol: 'US100',
    side: 'SELL',
    lots: 0.6,
    entry: 18420.0,
    current: 18388.0,
    pnl: 192.0,
    openedAt: '10:15',
  },
  {
    id: 't3',
    symbol: 'BTCUSD',
    side: 'BUY',
    lots: 0.1,
    entry: 64210,
    current: 63980,
    pnl: -230.0,
    openedAt: '11:03',
  },
];

export const SCANNER_HITS: ScannerHit[] = [
  { symbol: 'XAUUSD', signal: 'BUY', adx: 31.4, strength: 88, timeframe: 'M15' },
  { symbol: 'US30', signal: 'BUY', adx: 27.9, strength: 74, timeframe: 'H1' },
  { symbol: 'GER40', signal: 'SELL', adx: 26.2, strength: 69, timeframe: 'M30' },
  { symbol: 'US500', signal: 'SELL', adx: 25.6, strength: 61, timeframe: 'M15' },
];

export const EQUITY_CURVE: EquityPoint[] = [
  { label: 'Mon', value: 10000 },
  { label: 'Tue', value: 10240 },
  { label: 'Wed', value: 10180 },
  { label: 'Thu', value: 10620 },
  { label: 'Fri', value: 11050 },
  { label: 'Sat', value: 11320 },
  { label: 'Sun', value: 11875 },
];

export const TEAM_MESSAGES: ChatMessage[] = [
  {
    id: 'm1',
    author: 'Marcus',
    initials: 'M',
    text: 'Welcome to the Sinai desk 🙏 Gold is setting up nicely on M15.',
    time: '08:30',
    mine: false,
    isAdmin: true,
  },
  {
    id: 'm2',
    author: 'Daniel',
    initials: 'D',
    text: 'Bot just took the XAUUSD long, ADX confirmed above 25.',
    time: '09:43',
    mine: false,
  },
  {
    id: 'm3',
    author: 'You',
    initials: 'Y',
    text: 'Switched mine to Medium risk for the London session.',
    time: '09:50',
    mine: true,
  },
  {
    id: 'm4',
    author: 'Marcus',
    initials: 'M',
    text: 'Good call. Keep an eye on US30, scanner is flagging it.',
    time: '09:52',
    mine: false,
    isAdmin: true,
  },
];
