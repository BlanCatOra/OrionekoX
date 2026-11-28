import 'dart:io' show InternetAddress, InternetAddressType;

bool isOxPrivateHarnessAddress(InternetAddress address) {
  final parts = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    return parts[0] == 10 ||
        (parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31) ||
        (parts[0] == 192 && parts[1] == 168) ||
        (parts[0] == 100 && parts[1] >= 64 && parts[1] <= 127);
  }
  return address.type == InternetAddressType.IPv6 && parts[0] == 0xfd;
}
