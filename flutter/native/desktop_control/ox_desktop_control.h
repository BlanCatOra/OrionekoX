#ifndef OX_DESKTOP_CONTROL_H_
#define OX_DESKTOP_CONTROL_H_

#include <chrono>
#include <iostream>
#include <optional>
#include <sstream>
#include <string>
#include <vector>

namespace ox {
struct DesktopWindow {
  int id;
  std::string title, application;
};

struct DesktopElement {
  int id, depth;
  std::string name, role;
  bool click, edit;
};

class DesktopControl {
 public:
  virtual ~DesktopControl() = default;
  virtual bool Available() = 0;
  virtual std::vector<DesktopWindow> Windows() = 0;
  virtual bool Select(int id) = 0;
  virtual std::optional<std::vector<DesktopElement>> Snapshot() = 0;
  virtual bool Click(int id) = 0;
  virtual bool SetText(int id, const std::string& text) = 0;
  virtual void Release() = 0;
};

inline void WriteJsonString(std::ostream& out, const std::string& text) {
  static const char hex[] = "0123456789abcdef";
  out << '"';
  for (unsigned char ch : text) {
    if (ch == '"' || ch == '\\') {
      out << '\\' << static_cast<char>(ch);
    } else if (ch < 0x20) {
      out << "\\u00" << hex[ch >> 4] << hex[ch & 15];
    } else {
      out << static_cast<char>(ch);
    }
  }
  out << '"';
}

inline int RunDesktopControl(DesktopControl& control) {
  using namespace std;
  ios::sync_with_stdio(false);
  cin.tie(nullptr);
  string line;
  while (getline(cin, line)) {
    istringstream request(line);
    string operation;
    request >> operation;
    if (operation == "windows") {
      if (!control.Available()) {
        cout << "{\"ok\":false,\"windows\":[]}" << endl;
        continue;
      }
      cout << "{\"ok\":true,\"windows\":[";
      bool comma = false;
      for (const auto& item : control.Windows()) {
        if (comma) cout << ',';
        comma = true;
        cout << "{\"id\":" << item.id << ",\"title\":";
        WriteJsonString(cout, item.title);
        cout << ",\"application\":";
        WriteJsonString(cout, item.application);
        cout << '}';
      }
      cout << "]}" << endl;
    } else if (operation == "snapshot") {
      const auto elements = control.Snapshot();
      if (!elements) {
        cout << "{\"ok\":false}" << endl;
        continue;
      }
      cout << "{\"ok\":true,\"elements\":[";
      bool comma = false;
      for (const auto& item : *elements) {
        if (comma) cout << ',';
        comma = true;
        cout << "{\"id\":" << item.id << ",\"depth\":" << item.depth
             << ",\"click\":" << (item.click ? "true" : "false")
             << ",\"edit\":" << (item.edit ? "true" : "false")
             << ",\"name\":";
        WriteJsonString(cout, item.name);
        cout << ",\"role\":";
        WriteJsonString(cout, item.role);
        cout << '}';
      }
      cout << "]}" << endl;
    } else if (operation == "release") {
      control.Release();
      cout << "{\"ok\":true}" << endl;
    } else {
      int id = -1;
      if (!(request >> id) || id < 0) return 2;
      bool success = false;
      if (operation == "select") {
        success = control.Select(id);
      } else if (operation == "click") {
        success = control.Click(id);
      } else if (operation == "type") {
        int size = -1;
        if (!(request >> size) || size < 0 || size > 32768) return 2;
        string text(static_cast<size_t>(size), '\0');
        if (!cin.read(text.data(), size) || cin.get() != '\n') return 2;
        if (text.find('\0') == string::npos) success = control.SetText(id, text);
      }
      cout << (success ? "{\"ok\":true}" : "{\"ok\":false}") << endl;
    }
  }
  return 0;
}
}  // namespace ox

#endif  // OX_DESKTOP_CONTROL_H_
