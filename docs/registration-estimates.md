# Registration estimates

The ID-to-month anchor table in `SkygramRegistrationEstimate.swift` is adapted from [WireCatLabs/tg-cli, profile.ts](https://github.com/WireCatLabs/tg-cli/blob/8ac850e23810ae3bc3b9746deafb034ed65cd502/src/telegram/profile.ts), Apache-2.0. That source describes its reference data and methodology, including the public [telegram-id-age dataset](https://github.com/Jobians/telegram-id-age/tree/86605dc). See `licenses/Apache-2.0.txt` for its license.

The table is an approximation, not an official Telegram mapping. The Telegram-provided registration month takes precedence. NortGram never extrapolates beyond the included data and returns no estimate for the gap before 52-bit IDs. The last public-data anchor is used only as an upper boundary; bands at or above 8 billion, whose fit also incorporates private samples, are not used.
