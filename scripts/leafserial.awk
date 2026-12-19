# Print the serial number (lowercase hex, no leading zeros) of a DER
# certificate from stdin, hex-encoded, e.g. `od -An -v -tx1 | tr -d ' \n'`.
#
# X.509: SEQUENCE { SEQUENCE { [0] version?, INTEGER serialNumber, ... } ... }

function byte_at(i) {
  return hv(substr(h, i, 1)) * 16 + hv(substr(h, i + 1, 1))
}

function hv(c) {
  return index("0123456789abcdef", c) - 1
}

# Read one TLV at 1-based char index i.  Sets TAG, LEN, VAL (VAL is 1-based
# index of the value).  Returns the index just past the TLV.
function tlv(i,   b, n, j, len, val, p) {
  TAG = byte_at(i)
  i += 2
  b = byte_at(i)
  i += 2
  if (b < 128) {
    len = b
  } else {
    n = b - 128
    len = 0
    for (j = 0; j < n; j++) {
      len = len * 256 + byte_at(i)
      i += 2
    }
  }
  LEN = len
  VAL = i
  return i + len * 2
}

{
  h = tolower($0)
  gsub(/[^0-9a-f]/, "", h)
  if (substr(h, 1, 2) != "30") exit 1

  # certificate SEQUENCE
  tlv(1)
  if (TAG != 48) exit 1
  i = VAL

  # tbsCertificate SEQUENCE
  tlv(i)
  if (TAG != 48) exit 1
  i = VAL

  # optional [0] EXPLICIT version
  if (byte_at(i) == 160) {
    tlv(i)
    i = VAL + LEN * 2
  }

  # serialNumber INTEGER
  if (byte_at(i) != 2) exit 1
  tlv(i)
  ser = ""
  for (j = 0; j < LEN; j++) {
    ser = ser sprintf("%02x", byte_at(VAL))
    VAL += 2
  }
  sub(/^0+/, "", ser)
  if (ser == "") ser = "0"
  print ser
}
