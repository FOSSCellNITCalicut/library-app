# QR Scanner

Opened from the **SCAN** button in the bottom navigation bar. Scans the QR code
shown by the [Library Kiosk](https://github.com/FOSSCellNITCalicut/Library-Kiosk)
and displays the decoded payload. Nothing is sent to the backend yet.

**Files**

| File | Purpose |
| :---- | :---- |
| `lib/qrScannerPage.dart` | Camera screen and result panel |
| `lib/models/kiosk_qr_payload.dart` | Parses the QR text into `KioskQrPayload` |

**Payload**

| Field | Type |
| :---- | :---- |
| version | Integer |
| reader_id | String |
| items | List of String (book IDs, leading zeros are significant) |
| issued_at | Integer (Unix seconds) |
| nonce | String |
| signature | String |

---

**Notes**

* Uses `mobile_scanner` (ML Kit on Android, Apple Vision on iOS). Decoding happens on the device.
* The app only checks the shape of the payload. Signature, expiry and nonce checks belong to the backend.
* The kiosk payload expires a few seconds after `issued_at`, so it has to be submitted right after scanning.
* Debug builds also log the payload, prefixed with `[QR SCAN]`.
