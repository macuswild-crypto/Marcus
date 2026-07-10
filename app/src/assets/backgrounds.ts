import { ImageSourcePropType } from 'react-native';

// Per-section background "atmosphere" images.
//
// These sit BEHIND the whole screen so the mood changes as you move around the
// app (Trade / Account / Team / Profile / Login). They are NOT used on the
// charts — charts stay clean black or white.
//
// To use your images:
//   1. Drop files into  app/assets/   e.g.  bg-trade.png, bg-account.png ...
//   2. Replace the matching null below, e.g.:
//        trade: require('../../assets/bg-trade.png'),
//
// While a slot is null the app shows a tasteful colored gradient atmosphere
// instead, so everything still runs without the images present.

export type ScreenKey = 'login' | 'trade' | 'account' | 'team' | 'profile';

export const SCREEN_BACKGROUNDS: Record<ScreenKey, ImageSourcePropType | null> = {
  login: null,
  trade: null,
  account: null,
  team: null,
  profile: null,
};
