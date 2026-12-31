# DELIGO public pilot site
Cloudflare Pages project: deligo-dz. Production Git branch: website.
Build from repository root:
```sh
mkdir -p deligo_website/assets && cp deligo_rider/assets/deligo_launch/*.png deligo_website/assets/ && cp deligo_rider/assets/deligo_fonts/* deligo_website/assets/
```
Output directory: deligo_website. No API keys or server required. The site is noindexed for testing.
Pages: /, /downloads/, /support/, /faq/, /privacy/, /terms/.
Arabic, French and English translations are in site.js. All pages use the same local language preference.
## Android downloads
Do not publish an unsigned, incompatible or untested package. Current manifest entries are null because no verified APK release assets are available.
When a verified APK is ready, check the package ID and signing certificate with Android SDK tools, test installation/login with the test backend, compute SHA-256 and size, and upload the exact artifact to a **public GitHub Release** on SELLERXP/DELIGO (not to Pages, which has a per-file limit).
Replace the corresponding null in downloads.json with the verified values:
```json
{
  "url": "https://github.com/SELLERXP/DELIGO/releases/download/RELEASE_TAG/VERIFIED_FILENAME.apk",
  "version": "VERSION",
  "bytes": 123,
  "sha256": "64 hexadecimal characters from the actual file"
}
```
The values in this example are placeholders, not working assets. Never add a download link until the asset and package have been verified. Keep debug/test builds labeled test and do not distribute signing keys or privileged credentials. The app link is still available even when the manifest is empty.
## Support and legal
Support leads customers and approved drivers to authenticated in-app tickets. No external support email or phone is invented. Confirm a restaurant/public support channel before advertising it.
The privacy notice and test use terms are provisional. Before real commercial operation, identify the legal operator, address, contact, applicable licenses/registration, retention/processing purposes, cross-border data arrangements, and fees/cancellation/refund rules; obtain qualified legal review and update the policy. The website itself does not collect tickets or passwords.
