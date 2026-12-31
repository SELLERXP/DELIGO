# DELIGO Step 49 — Emerald Motion + service operations
- Design branch incorporated: seven changes to shared themes and kitchen workflow.
- Apply `sql/step49_partner_support.sql` once to the existing Deligo-Dev database, then execute `sql/step49_support_verify.sql` to test partner create/idempotency, owner isolation, admin reply and role preservation. The verification rolls back all its fixture tickets.
- Partner support entry: toolbar headset and Settings; categories for account, restaurant approval, menu/photos and orders. Pending, approved, rejected and suspended registered restaurants may contact support; no ride binding is permitted. Existing customer/driver API and admin update contract remain unchanged.
- Android source versions: 1.2.0+3. Apps check only the official static verified APK manifest and link to the official website; no forced update/automatic install. Tests cover malicious hosts, invalid/missing SHA, invalid build and role separation.
- Website remains on branch website; the application test builds on main run analyze/test BEFORE deploying. Do not distribute test-signed APKs as production or claim coverage without staff review.
