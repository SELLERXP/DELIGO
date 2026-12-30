# DELIGO test hosting — Cloudflare Pages (Free)
This deploys the existing Flutter apps as four independent static sites, with a separate origin per app, using the existing Supabase development project. No new database or paid runtime. No real payments. Deploy only test accounts / test data.
 
Connect the GitHub repository SELLERXP/DELIGO to Cloudflare Pages. Use the Free plan and Git integration; do not select Workers paid, buy domains, add payment methods, or turn on metered services. Each Pages project uses branch main, framework preset None, and the repository root as its root directory. Create the following four projects separately (names offered are suggestions; the actual free hostname depends on availability).

| Role | Project name | Build command | Build output directory |
| --- | --- | --- | --- |
| rider | deligo-rider-test | bash deployment/cloudflare-build.sh rider | deligo_rider/build/web |
| driver | deligo-driver-test | bash deployment/cloudflare-build.sh driver | deligo_driver/build/web |
| partner | deligo-partner-test | bash deployment/cloudflare-build.sh partner | deligo_partner/build/web |
| admin | deligo-admin-test | bash deployment/cloudflare-build.sh admin | deligo_admin/build/web |

For each project set the production build environment variable DELIGO_PUBLIC_CONFIG_JSON in the protected dashboard configuration. Its JSON object must contain SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY (sb_publishable_...). Rider and Driver also need GEOAPIFY_API_KEY for the map. These are client values, embedded in compiled browser JavaScript, and visible to users; never put a service_role/secret key, database password, private key, Firebase service account, or personal information in this variable. The build script copies only the needed values without printing them.

For a Windows developer, copy only these keys from the existing local dev configuration to your clipboard:
```powershell
$d = Get-Content -LiteralPath "$env:LOCALAPPDATA\Deligo\dev-config.json" -Raw | ConvertFrom-Json
@{SUPABASE_URL=$d.SUPABASE_URL;SUPABASE_PUBLISHABLE_KEY=$d.SUPABASE_PUBLISHABLE_KEY;GEOAPIFY_API_KEY=$d.GEOAPIFY_API_KEY} | ConvertTo-Json -Compress | Set-Clipboard
```
Paste directly in the hosting dashboard, not in GitHub source or chat.

After each successful deployment, record the actual pages.dev URL, verify the application/login screen in an incognito window, then test each role with its corresponding approved test account. For Google OAuth only, add the exact verified URLs to the Supabase Auth redirect allow list; leave existing local and mobile redirects intact. Restrict the client mapping key to the actual approved web origins where possible without disabling Android usage; maintain the existing server-side routing key separately. Keep payment disabled and remain within free quotas for Supabase, Geoapify and hosting. Do not treat this test deployment as production certification.
