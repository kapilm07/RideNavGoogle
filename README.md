# RideNav G (Google version)

ZARAA shows Google's turn arrow, distance, road instruction, speed and ETA. It does not show a map.
The ZARAA firmware does not change.

## 1. Google Cloud (console.cloud.google.com)
1. Create a project and add billing (a card is required).
2. APIs & Services > Library: enable "Navigation SDK", "Maps SDK for iOS" and "Places API (New)".
3. APIs & Services > Credentials: Create API key. Restrict it to those three APIs.
4. Billing > Budgets & alerts: create a small budget with email alerts. Alerts warn you; they do not stop charges.

Do not put the key in GitHub or in a chat. You paste it in the app.

## 2. Build (new GitHub repository)
1. Create a NEW repository, so your working app is not touched.
2. Upload everything in this folder, including .github.
3. Actions > RideNav Google > wait for green > download RideNav-google.

## 3. Install
Unzip, install RideNav-google.ipa with Sideloadly (keep app extensions). "RideNav G" appears next to your old app.

## 4. Use
1. Close the old RideNav app fully. Only one app can connect to ZARAA.
2. Open RideNav G, paste the key, allow location and Bluetooth, accept Google's terms.
3. Search a place (or long-press the map, or type "lat, lon") > Start navigation.
4. First test standing outside, then with the phone locked.
