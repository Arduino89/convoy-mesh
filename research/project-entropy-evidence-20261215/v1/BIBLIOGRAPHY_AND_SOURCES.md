# Fonti Bibliografiche e Documentazione Tecnica

1. **Teoria dell'Informazione e Codifica Entropica**
   - C. E. Shannon, *"A Mathematical Theory of Communication"*, Bell System Technical Journal, vol. 27, pp. 379–423, 623–656, 1948.
   - S. W. Golomb, *"Run-length encodings"*, IEEE Transactions on Information Theory, vol. 12, no. 3, pp. 399–401, 1966.
   - R. F. Rice, *"Some Practical Universal Noiseless Coding Techniques"*, JPL Publication 79-22, NASA Jet Propulsion Laboratory, 1979.
   - **CCSDS 121.0-B-3**, *"Lossless Data Compression"*, Recommended Standard, Blue Book, Consultative Committee for Space Data Systems, 2020 (Adaptive Rice-Golomb block entropy coding).
   - J. Duda, *"Asymmetric numeral systems: entropy coding combining speed of Huffman coding with compression rate of arithmetic coding"*, arXiv:1311.2540, 2013.

2. **Compressione di Traiettorie, Serie Temporali e Semplificazione Spazio-Temporale**
   - N. Merhav, M. Feder, *"Universal prediction"*, IEEE Transactions on Information Theory, vol. 44, no. 6, pp. 2124–2147, 1998.
   - T. Pelkonen et al., *"Gorilla: A Fast, Scalable, In-Memory Time Series Database"*, PVLDB, vol. 8, no. 12, pp. 1816–1827, 2015.
   - D. H. Douglas, T. K. Peucker, *"Algorithms for the reduction of the number of points required to represent a digitized line or its caricature"*, Cartographica, vol. 10, no. 2, pp. 112–122, 1973.
   - N. Meratnia, R. A. de By, *"Spatiotemporal compression techniques for moving point objects"* (Synchronous Euclidean Distance — SED), EDBT 2004, LNCS vol. 2992, pp. 765–782, 2004.

3. **Crittografia Applicata, Alberi di Merkle e Riconciliazione Distribuita**
   - R. C. Merkle, *"A Digital Signature Based on a Conventional Encryption Function"*, CRYPTO '87, LNCS vol. 293, pp. 369–378, 1988.
   - O. Goldreich, S. Goldwasser, S. Micali (GGM), *"How to construct random functions"*, Journal of the ACM, vol. 33, no. 4, pp. 792–807, 1986 (derivazione deterministica PRF dei salt per foglie Merkle redigibili).
   - **FIPS 186-5 / IEEE Std 1363**, *Digital Signature Standard (ECDSA P-256 fixed-width 64-byte `r || s` representation)*.
   - **NIST SP 800-38D**, *Recommendation for Block Cipher Modes of Operation: Galois/Counter Mode (GCM) and GMAC*, 2007.
   - Y. Minsky, A. Trachtenberg, R. Zippel, *"Set reconciliation with nearly optimal communication complexity"*, IEEE Transactions on Information Theory, vol. 49, no. 9, pp. 2213–2218, 2003.

4. **Protocolli Wireless, Propagazione RF e Piattaforma Android**
   - **ITU-R Recommendation P.833-10**, *"Attenuation in vegetation"*, International Telecommunication Union, 2021.
   - **Wi-Fi Alliance**, *Wi-Fi Peer-to-Peer (P2P) Technical Specification v1.7* (Wi-Fi Direct GO, Client PSM, Notice of Absence, OppPS) & *Wi-Fi Aware (Neighbor Awareness Networking — NAN) Specification v3.2*.
   - **Bluetooth SIG**, *Bluetooth Core Specification v5.3*, Vol. 6, Part B (Legacy Advertising PDU 31-byte limit, 1M PHY & Coded PHY link budgets).
   - **Android Open Source Project (AOSP)**, `WifiP2pManager`, `WifiP2pConfig.Builder` (API 29+ `GROUP_OWNER_BAND_2GHZ`), `WifiAwareManager` (`DiscoverySession.sendMessage`, `WifiAwareNetworkSpecifier`), `WifiLockManager` (Android 10+ screen-off semantics for `WIFI_MODE_FULL_LOW_LATENCY` & `WIFI_MODE_FULL_HIGH_PERF`), `BluetoothLeScanner` screen-off scan filters.
   - **Codice sorgente Convoy Mesh**: Branch `experiment/wifi-direct-offline-lab-20261121` (PR #10, commit `58cf313cb0768e52790650449e311e723698f858`, Outdoor `+46` `7ba7cfd19ae0332e529587647c6208ece6fb6db0`).
