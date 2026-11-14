# Licensing

OrionekoX is licensed under the **GNU Affero General Public License, version 3
or (at your option) any later version** (AGPL-3.0-or-later).

## Why AGPL-3.0-or-later

The project's UI layer was originally derived from Telegram for Android,
which is distributed under GPL-2.0-or-later. That "or later" clause is what
permits taking the combined work to any later GPL-family license, including
AGPL-3.0-or-later. It is no longer a fork: as of 0.97.0 none of that code
remains (see below), so what ships today is an independent work that carries
the licence forward.

AGPL rather than plain GPL because this app talks to model providers and can
be fronted by a service. AGPL-3.0-or-later triggers on distribution; a hosted
deployment would otherwise be able to run modified code without publishing it.
AGPL §13 closes that: if users interact with a modified version over a
network, they get the source.

As of 0.97.0 the Telegram-derived code is gone: `org/telegram/ui`,
`org/telegram/messenger`, `org/telegram/tgnet`, the native `libtmessages`
layer and every media/voice dependency were removed. What remains is
`org.telegram.ox` (all original) plus a small set of third-party libraries
whose licenses are all v3-compatible:

Note: PRoot is GPL-2.0-or-later, so the combined work is distributed under
AGPL-3.0-or-later, which is a v3-family license that the "or later" clause
permits.

| Component | License | v3-compatible |
|---|---|---|
| PRoot | GPL-2.0-or-later | yes (the "or later" clause) |
| talloc | LGPL-3.0-or-later | yes |
| libandroid-shmem | BSD-3-Clause | yes |
| libvterm | MIT | yes |
| AndroidX | Apache-2.0 | yes |
| Google Play Services Vision | proprietary | yes (separate work, no linking restriction) |

We stay on AGPL-3.0-or-later rather than dropping to GPL-2.0 because:

- PRoot is GPL-2.0-or-later, so a v3-family combination is clean.
- v3 closes the "TiVoisation" gap: a device that ships the app must let the
  user run a modified version.
- AGPL §13 closes the network gap: a hosted or service-fronted deployment
  must publish its source too.
- The upstream work was done under a v2-or-later grant; an AGPL-3.0-or-later
  continuation honours that grant rather than narrowing it.

## What you must do if you distribute or host

- Publish the corresponding source under AGPL-3.0-or-later.
- Keep the copyright, license and attribution notices intact.
- Do not add restrictions on top of the license (AGPL §10, via AGPL §7).
- If you ship hardware with the app preinstalled, provide installation
  information for modified versions (AGPL §6, the anti-Tivoisation term,
  incorporated by AGPL §13).
- If you let users interact with a modified version over a network, offer
  them that version's source (AGPL §13).

## Third-party assets and data

- Chinese UI translations: community Telegram language packs and machine
  translation with the OPUS-MT en→zh model (Helsinki-NLP, CC-BY-4.0).
- Provider brand icons: [simple-icons](https://github.com/simple-icons/simple-icons)
  (CC0-1.0) and [lobe-icons](https://github.com/lobehub/lobe-icons) (MIT).
- Provider names and logos are trademarks of their respective owners and are
  used only to identify the configured service.

## Trademarks

OrionekoX is not affiliated with, endorsed by, or sponsored by Telegram
Messenger LLP. "Telegram" is a trademark of Telegram Messenger LLP.

The app no longer speaks the Telegram protocol, connects to Telegram servers,
or presents a Telegram UI. The name appears only in attribution and in the
historical record.
