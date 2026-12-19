# Restaurant POS

Flutter and Riverpod restaurant POS with Supabase Auth, menu management, orders and a sales dashboard.

## Try the dashboard

Run `flutter run -d chrome -t lib/preview.dart` after installing dependencies. This separate entry point uses in-memory sample data. It never connects to Supabase. Restarting resets changes.

## Set up the database

For a new project, apply [the dashboard migration](supabase/migrations/20261216115758_dashboard.sql) followed by [live tables](supabase/migrations/20261216123300_live_tables.sql) once in the Supabase SQL Editor or with your normal Supabase migration workflow. Use the same project for authentication and the database. Then apply [menu photos and categories](supabase/migrations/20261216125012_menu_photos_categories.sql). Then apply [order history](supabase/migrations/20261217120827_order_history.sql). Finish with [open order editing](supabase/migrations/20261217121913_edit_orders.sql). All five migrations are already deployed on Restaurant POS. Existing accounts start with empty menus.

After applying the migration, run [the read-only deployment checks](supabase/verify_dashboard.sql) in the same project's SQL Editor. Expect five rows with `passed = true`. These checks inspect database permissions without inserting test orders or reading customer data.

Each account owns a separate menu and order history. The restaurant name comes from editable profile metadata and is only used for display. Staff sharing requires a separate membership model. Do not share account credentials.

## Run locally

Install Flutter with Dart 3.11.4 or later. On Windows, enable Developer Mode if Flutter reports missing symlink support for plugins. Then run these commands in PowerShell.

```powershell
flutter pub get
Copy-Item config.example.json config.json
```

In Supabase, enable the Email provider in Authentication. Set the Auth Site URL to a page your users can reach after confirming their email. For local web testing use `http://localhost:7357`. Native users can return to the app manually after confirming in a browser.

Fill in the ignored `config.json` file with the project's HTTPS URL and publishable key. Use only a client key. Build-time configuration is visible in the app binary. Never include a secret or service-role key.

```powershell
flutter run -d chrome --web-port 7357 --dart-define-from-file=config.json
```

For native targets, use `flutter devices` and replace `-d chrome --web-port 7357` with the desired device selector. iOS and macOS builds require a Mac. Pass the same configuration flag for release builds and restart the app after changing values.

Running without configuration allows form previews and validation. Submission reports the missing configuration.

## Verify a live project

1. Create an account with an inbox you control and a password of at least eight characters.
2. If confirmations are enabled, open the email link and sign in. Otherwise the app opens the signed-in screen directly.
3. Verify the email in Supabase Authentication and check the user's `restaurant_name` metadata.
4. Restart the app and check that the session remains active. Sign out and check that the login form returns.

5. Add a menu item and create an order. Use a test project to exercise cancellations and cash payments. Closed tickets cannot be reopened in this version.

## Operating assumptions

Prices use whole-number MMK amounts. Totals sum the menu prices without separate taxes, tips or discounts. Confirming cash records a completed payment and does not charge a card. Sales use the close time in the device's local time zone. Use the same time zone on all devices.

The dashboard listens to owner-specific Supabase Realtime events for tables, menu items and orders. It also refreshes after changes, on resume, and every 45 seconds while active. Tap refresh to check for changes immediately. Orders opens on the current calendar month. Use the arrows to review previous months, or choose a date for one day's tickets. The monthly summary always covers the entire selected month regardless of filters. All orders includes open, paid and cancelled tickets by creation date. Paid sales counts payments by close date, including orders opened in an earlier month. Totals are calculated from the database on demand, so a past month's open and cancelled amounts can change as orders close. The dashboard shortcuts show all open orders or today's payments across creation dates. Top sellers group by the item name at checkout.

## Automated checks

```powershell
flutter analyze
flutter test
```

Widget tests simulate the account service and never send credentials or email.

To test the migration on a disposable PostgreSQL instance with Node.js, install `@electric-sql/pglite` in a temporary folder and run `node tool/check_database.cjs <absolute-path-to-the-pglite-package>`. The script creates mock auth roles and checks account isolation, price validation, retries and closing tickets.


## Owner sign-in

Each Supabase user ID owns one independent menu and order history. A restaurant name is a display label. Two owners choosing the same label still have separate data. Owners enter their restaurant name during email registration. Owners who already have an account should use the same verified email address to access it.

Email confirmation is enabled. If sign-in reports an unconfirmed email, choose **Resend confirmation email**, check the inbox and spam folder, and open the latest link. Return to the app and sign in if the link opened on another device. Supabase throttles repeated requests.


## Dining room

Open Tables to add table labels and seat counts. Select an available table to start a dine-in order. A table with an open order shows Not Available. Tap the pencil or choose View order → Edit order to add items or adjust quantities. Save changes keeps the ticket number and table. Cancel the order to remove all items. Payment or cancellation returns the table to service. Removing a table archives it and preserves past orders.

To check synchronization, sign into the same restaurant account on two devices. Wait for Live on both, start an order on one and check that the table changes on the other. Edit the order on the second device and check the new total on the first. Separate accounts use independent floors.


## Menu photos and categories

Open Menu and add or edit a dish. Choose a photo from the gallery or take one on a phone. Desktop uses a file chooser. Web camera capture depends on the browser and device. Select Save item to upload the preview to private storage. Removing a photo takes effect when you save.

Enter a category or choose an existing one. Blank categories become Uncategorized. Use the filters on Menu and New order to browse dishes by category. Prices are entered in whole kyat.


