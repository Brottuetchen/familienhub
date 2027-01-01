# Kiosk mode: a tablet on the wall

Kiosk mode turns a device into the family's wall display: clock, weather and the cards of "Today" in large, without a menu. It works in the Android app, the web app and the iPhone/iPad app.

![Kiosk mode on a tablet](screenshots/en/kiosk.png)

Try it in the [demo](https://brottuetchen.github.io/familienhub/demo/?lang=en&kiosk=1).

## Set it up

1. **Create an account for the tablet.** An admin adds a person under *Administration → Family & roles*, for example "Kitchen", with the role **Guest**. Whoever stands at the tablet acts with this account, so do not use your own.

   | Role | What people can do at the tablet |
   |---|---|
   | Guest (recommended) | see everything shared, add and tick off shopping |
   | Child | also tick off tasks (they count as done by the tablet's account) |
   | Partner | also control lights, switches and scenes |

   The server enforces this, see [Roles](security.md#roles). Birthdays are not shown to guests.
2. **Sign in on the tablet** with this account.
3. **Choose the cards** with *Today → Customise Today*. Kiosk mode uses the same order and hides the same cards. Without an arrangement it starts with events, tasks and shopping.
4. Open *More → Settings → Kiosk mode*, pick a size and, if you like, a PIN. Then tap **Start kiosk mode**.

The device remembers the mode: after a restart the app opens it again.

## Leave it

Press and hold the **clock**. With a PIN set, enter it; after five wrong attempts there is a pause of 30 seconds.

The PIN only keeps children and guests from leaving by accident. It does not protect the account: someone with access to the device can still close the app. To lock the device to the app, use *screen pinning* on Android or *Guided Access* on an iPad. Forgot the PIN? Delete the app's data (or the website data in the browser) and sign in again.

## Good to know

- **Refresh:** the page reads its data every minute, the house tiles every 15 seconds. Without a network it keeps the last data and shows a crossed-out cloud.
- **Screen:** it stays on while kiosk mode is open. In the browser this needs **HTTPS** (or `localhost`), otherwise set the device to keep its screen on.
- **Full screen:** the browser only allows it after a tap. Tap the page once after a reload, or install the web app on the home screen.
- **Notifications:** the kiosk does not ask for push notifications.
- **Sign-in:** the session renews itself. After more than seven days switched off, sign in again.
