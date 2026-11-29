# Licensing

OrionekoX is licensed under the **GNU Affero General Public License, version 3
or (at your option) any later version** (AGPL-3.0-or-later).

## Source and notices

See [LICENSE](../LICENSE) for the project's license text and [NOTICE](../NOTICE)
for upstream attribution, original copyright notices and third-party
components. The [Android license assets](../flutter/android/app/src/main/assets/licenses)
include the licenses for PRoot, talloc and libandroid-shmem. The [PRoot source notice](../flutter/android/app/src/main/assets/licenses/proot-SOURCE-OFFER.md)
lists its source location. The terminal module supplies the [libvterm license](../TMessagesProj_Terminal/src/main/assets/oxlicenses/libvterm.txt).

Some older versions include code and resources from Telegram for Android.
Use the license and attribution that shipped with the version you are
redistributing, together with its corresponding source.

## Third-party assets and data

- Chinese UI translations: community Telegram language packs and machine
  translation with the OPUS-MT en→zh model (Helsinki-NLP, CC-BY-4.0).
- Provider brand icons: [simple-icons](https://github.com/simple-icons/simple-icons)
  (CC0-1.0) and [lobe-icons](https://github.com/lobehub/lobe-icons) (MIT).
- The offline assessment contains public-domain IPIP-NEO-120 items by John A.
  Johnson (2014), in the Mandarin translation provided by Zhongyang Xu.
  [Item source](https://ipip.ori.org/Mandarin%20translation%20of%20IPIP-NEO-120.htm) ·
  [IPIP permission](https://ipip.ori.org/newPermission.htm)
- Provider names and logos are trademarks of their respective owners and are
  used only to identify the configured service.

## Linux system libraries

The Linux runner dynamically links the system libsecret and OpenSSL libcrypto. libsecret is licensed under LGPL-2.1-or-later. OpenSSL uses Apache-2.0 from version 3.0 onward and the OpenSSL and SSLeay licenses in 1.1.1. [libsecret](https://gnome.pages.gitlab.gnome.org/libsecret/) · [OpenSSL licensing](https://www.openssl-library.org/source/license/)

## Trademarks

OrionekoX is not affiliated with, endorsed by, or sponsored by Telegram
Messenger LLP. "Telegram" is a trademark of Telegram Messenger LLP.

## Local memory embeddings

Android bundles Microsoft's ONNX Runtime CPU under the MIT license. The
native binding uses the public ONNX Runtime C API header. The optional
BAAI Chinese embedding model is available under MIT and is downloaded
separately. [Android runtime license and component notices](../flutter/android/app/src/main/assets/licenses/onnxruntime.txt) · [Bundled C API license](../flutter/packages/ox_cpu_embedding/native/third_party/LICENSE) · [Model revisions and checksums](MEMORY-SEARCH.md)
