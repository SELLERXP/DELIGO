# DELIGO FLOW — 1.2.2 (test)

Original UI refresh across Rider, Driver, Partner and Admin. The approved concept boards are design references, not factual content.

- Rider: asymmetric services; pickup/search cards; attributed map preview, persistent booking CTA, server-quoted fare, actual food catalog feature and parcel weight controls.
- Driver: service eligibility rows, optional dark overview map, prominent request fare, existing location/acceptance/earnings logic. Existing live map supports a selectable experimental dark style.
- Partner: tinted kitchen lanes, responsive menu table with actions, restaurant opening control using the existing revision-checked RPC.
- Admin: clearer operations dashboard; service counts are explicitly derived only from loaded records; navigation and existing administrative actions.
- All: Arabic/French/English, shared warm-white and deep-pine tokens. No new database migration, package ID, payment, withdrawal, or secret. No invented locations, prices, earnings, insurance, or dispatch eligibility.

The Admin API does not expose live fleet coordinates, so its dashboard uses truthful service activity instead of the fictional tracking map in the concept. The existing booking API provides one admin tariff, not three fake vehicle estimates. The driver overview does not claim a GPS fix; use the existing live dispatch map for the device location. Existing test restrictions remain.
