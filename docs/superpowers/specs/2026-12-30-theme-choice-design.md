# Light, dark or auto: design

Approved by the owner 2026-12-30.

**What:** a control to choose the app's theme, instead of always following the device.

**Behaviour**

- The Account menu on home has a three-way control above Sign out: Auto, Light, Dark.
- Auto follows the device's setting. It is the default, and what the app did before.
- A choice applies at once.
- It is kept on this device only, and not per account: it also applies to the sign-in screen, and survives signing out.
- It is read before the first frame, so the app never opens in one theme and switches to the other. If it can't be read, the app starts on Auto.

**Not included:** syncing the choice between devices, new colours, a settings screen.

**Approaches**

1. *Three-way control in the Account menu (picked).* One tap more, but it can go back to Auto and leaves the top bar alone.
2. *Sun/moon button in the top bar.* One tap, but Everything's bar already has four buttons on a phone, and a two-way button can't go back to following the device.

**Left to the builder:** icons and spacing; whether the menu stays open after a choice.
