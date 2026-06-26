import React from 'react';
import { createBottomTabNavigator } from '@react-navigation/bottom-tabs';
import { Ionicons } from '@expo/vector-icons';
import { useTheme } from '../theme/ThemeContext';
import { TradeScreen } from '../screens/TradeScreen';
import { MarketsScreen } from '../screens/MarketsScreen';
import { AccountScreen } from '../screens/AccountScreen';
import { TeamScreen } from '../screens/TeamScreen';
import { ProfileScreen } from '../screens/ProfileScreen';

const Tab = createBottomTabNavigator();

type IconName = keyof typeof Ionicons.glyphMap;

const ICONS: Record<string, { on: IconName; off: IconName }> = {
  Trade: { on: 'stats-chart', off: 'stats-chart-outline' },
  Markets: { on: 'pulse', off: 'pulse-outline' },
  Account: { on: 'wallet', off: 'wallet-outline' },
  Team: { on: 'chatbubbles', off: 'chatbubbles-outline' },
  Profile: { on: 'person', off: 'person-outline' },
};

export const Tabs: React.FC = () => {
  const { palette, accentHex } = useTheme();
  return (
    <Tab.Navigator
      screenOptions={({ route }) => ({
        headerShown: false,
        tabBarActiveTintColor: accentHex,
        tabBarInactiveTintColor: palette.textFaint,
        tabBarStyle: {
          backgroundColor: palette.bgElevated,
          borderTopColor: palette.border,
          height: 64,
          paddingTop: 8,
          paddingBottom: 10,
        },
        tabBarLabelStyle: { fontSize: 11, fontWeight: '700' },
        tabBarIcon: ({ focused, color, size }) => {
          const icon = ICONS[route.name];
          return <Ionicons name={focused ? icon.on : icon.off} size={size} color={color} />;
        },
      })}
    >
      <Tab.Screen name="Trade" component={TradeScreen} />
      <Tab.Screen name="Markets" component={MarketsScreen} />
      <Tab.Screen name="Account" component={AccountScreen} />
      <Tab.Screen name="Team" component={TeamScreen} />
      <Tab.Screen name="Profile" component={ProfileScreen} />
    </Tab.Navigator>
  );
};
