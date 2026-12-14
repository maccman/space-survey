import React from 'react';
import { registerRootComponent, requireNativeView } from 'expo';
const SpaceSurvey = requireNativeView('SpaceSurvey');
function App() {
  return <SpaceSurvey style={{flex: 1}} />;
}
registerRootComponent(App);
