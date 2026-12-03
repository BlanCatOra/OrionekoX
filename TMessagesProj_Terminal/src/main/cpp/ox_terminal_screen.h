#pragma once

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <deque>
#include <string>
#include <vector>
#include <vterm.h>

static uint32_t scalar(uint32_t cp) {
  return cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) ? 0xfffd : cp;
}
static void utf8(std::string &out, uint32_t ch) {
  ch = scalar(ch);
  if (ch <= 0x7f)
    out += char(ch);
  else if (ch <= 0x7ff) {
    out += char(0xc0 | (ch >> 6));
    out += char(0x80 | (ch & 63));
  } else if (ch <= 0xffff) {
    out += char(0xe0 | (ch >> 12));
    out += char(0x80 | ((ch >> 6) & 63));
    out += char(0x80 | (ch & 63));
  } else {
    out += char(0xf0 | (ch >> 18));
    out += char(0x80 | ((ch >> 12) & 63));
    out += char(0x80 | ((ch >> 6) & 63));
    out += char(0x80 | (ch & 63));
  }
}

struct Terminal {
  struct HistoryRow {
    std::vector<VTermScreenCell> cells;
    bool continuation = false;
  };
  VTerm *vt;
  VTermScreen *screen;
  VTermPos cursor{};
  bool visible = true, alternate = false;
  int historyLimit, scrollTotal = 0;
  int resizingRows = 0;
  std::deque<HistoryRow> history;
  std::string output;
  Terminal(int rows, int cols, int limit) : historyLimit(limit) {
    vt = vterm_new(rows, cols);
    screen = vterm_obtain_screen(vt);
    vterm_set_utf8(vt, 1);
    vterm_output_set_callback(
        vt,
        [](const char *b, size_t n, void *u) {
          static_cast<Terminal *>(u)->output.append(b, n);
        },
        this);
    static const VTermScreenCallbacks callbacks = {
        nullptr,
        nullptr,
        [](VTermPos p, VTermPos, int visible, void *u) {
          auto t = static_cast<Terminal *>(u);
          t->cursor = p;
          t->visible = visible;
          return 1;
        },
        [](VTermProp prop, VTermValue *value, void *u) {
          auto t = static_cast<Terminal *>(u);
          if (prop == VTERM_PROP_CURSORVISIBLE)
            t->visible = value->boolean;
          if (prop == VTERM_PROP_ALTSCREEN)
            t->alternate = value->boolean;
          return 1;
        },
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        [](void *u) {
          static_cast<Terminal *>(u)->history.clear();
          return 1;
        },
        [](int cols, const VTermScreenCell *cells, bool continuation, void *u) {
          auto t = static_cast<Terminal *>(u);
          t->history.push_back(
              HistoryRow{std::vector<VTermScreenCell>(cells, cells + cols),
                         continuation});
          if (!t->resizingRows) {
            t->scrollTotal++;
            t->trimHistory(cols);
          }
          return 1;
        }};
    vterm_screen_set_callbacks(screen, &callbacks, this);
    vterm_screen_callbacks_has_pushline4(screen);
    vterm_screen_set_scrollback_pop(
        screen, [](int cols, VTermScreenCell *cells, bool *continuation, void *u) {
          auto t = static_cast<Terminal *>(u);
          if (!cells)
            return t->history.empty() ? 0 : 1;
          if (t->history.empty())
            return 0;
          if (static_cast<int>(t->history.back().cells.size()) != cols)
            t->reflowHistory(cols);
          if (t->history.empty())
            return 0;
          const auto &row = t->history.back();
          std::copy(row.cells.begin(), row.cells.end(), cells);
          *continuation = row.continuation;
          t->history.pop_back();
          return 1;
        });
    vterm_screen_enable_altscreen(screen, 1);
    vterm_screen_enable_reflow(screen, true);
    VTermColor fg, bg;
    vterm_color_rgb(&fg, 245, 245, 247);
    vterm_color_rgb(&bg, 28, 30, 34);
    vterm_screen_set_default_colors(screen, &fg, &bg);
    vterm_screen_reset(screen, 1);
  }
  Terminal(const Terminal &) = delete;
  Terminal &operator=(const Terminal &) = delete;
  ~Terminal() { vterm_free(vt); }
  void resize(int rows, int cols) {
    // 夹到合法范围。rows/cols 为 0 会让下面的 reflow 除零
    // （col+width>cols 恒真 → current[col] 越界 → SIGFPE）。
    // 上限 1000x1000 防止恶意调用分配巨量内存。
    if (rows < 1)
      rows = 1;
    if (rows > 1000)
      rows = 1000;
    if (cols < 1)
      cols = 1;
    if (cols > 1000)
      cols = 1000;
    resizingRows = rows;
    vterm_set_size(vt, rows, cols);
    // A shrinking viewport can add rows in the previous width.
    if (!history.empty() && static_cast<int>(history.back().cells.size()) != cols)
      reflowHistory(cols);
    resizingRows = 0;
    trimHistory(cols);
    vterm_screen_flush_damage(screen);
  }

  int historyCapacity(int cols) const {
    return std::min(historyLimit, std::max(1, 250000 / cols));
  }

  void trimHistory(int cols) {
    const int capacity = historyCapacity(cols);
    while (static_cast<int>(history.size()) > capacity)
      history.pop_front();
  }

  void reflowHistory(int cols) {
    std::deque<HistoryRow> reflowed;
    const int capacity = historyCapacity(cols) + resizingRows;
    const auto append = [&](std::vector<VTermScreenCell> row, bool continuation) {
      reflowed.push_back(HistoryRow{std::move(row), continuation});
      if (static_cast<int>(reflowed.size()) > capacity)
        reflowed.pop_front();
    };
    VTermScreenCell blank{};
    blank.width = 1;
    vterm_state_get_default_colors(vterm_obtain_state(vt), &blank.fg, &blank.bg);
    size_t index = 0;
    while (index < history.size()) {
      bool continuation = history[index].continuation;
      std::vector<VTermScreenCell> row(cols, blank);
      int column = 0;
      do {
        const auto &source = history[index++].cells;
        size_t used = source.size();
        // Padding has no code point. An explicitly written space does.
        while (used && !source[used - 1].chars[0])
          used--;
        for (size_t i = 0; i < used; i++) {
          const auto &glyph = source[i];
          if (glyph.chars[0] == 0xffffffff)
            continue;
          const int width = glyph.width == 2 && cols > 1 ? 2 : 1;
          if (column + width > cols) {
            append(std::move(row), continuation);
            row.assign(cols, blank);
            column = 0;
            continuation = true;
          }
          row[column++] = glyph;
          if (width == 2) {
            row[column].chars[0] = 0xffffffff;
            row[column++].width = 0;
          }
        }
      } while (index < history.size() && history[index].continuation);
      append(std::move(row), continuation);
    }
    history.swap(reflowed);
  }

  std::string lineText(int row, int width, bool maskConcealed = false,
                       bool preserveSpaces = false) {
    std::string line;
    if (preserveSpaces) {
      while (width > 0 && cell(row, width - 1).chars[0] == 0)
        width--;
    }
    for (int col = 0; col < width; col++) {
      auto value = cell(row, col);
      if (value.chars[0] == 0xffffffff)
        continue;
      if (value.chars[0] == 0) {
        line += ' ';
        continue;
      }
      if (maskConcealed && value.attrs.conceal) {
        line.append(std::max(1, static_cast<int>(value.width)), ' ');
        continue;
      }
      for (uint32_t cp : value.chars) {
        if (!cp || cp == 0xffffffff)
          break;
        utf8(line, cp);
      }
    }
    while (!preserveSpaces && !line.empty() && line.back() == ' ')
      line.pop_back();
    return line;
  }
  std::string transcript() {
    int rows, cols;
    vterm_get_size(vt, &rows, &cols);
    std::string out;
    for (int r = 0; r < static_cast<int>(history.size()) + rows; r++) {
      int width = r < static_cast<int>(history.size())
                      ? static_cast<int>(history[r].cells.size())
                      : cols;
      out += lineText(r, width);
      out += '\n';
    }
    while (out.size() > 1 && out[out.size() - 1] == '\n' &&
           out[out.size() - 2] == '\n')
      out.pop_back();
    return out;
  }
  std::string historyText(size_t maxBytes, bool *truncated = nullptr) {
    int rows, cols;
    vterm_get_size(vt, &rows, &cols);
    const int scrolled = static_cast<int>(history.size());
    const int end = scrolled + (alternate ? 0 : rows);
    struct Line {
      std::string text;
      bool joinNext;
    };
    std::vector<Line> lines;
    size_t size = 0;
    bool omitted = false;
    for (int r = end - 1; r >= 0; r--) {
      if (!truncated && size >= maxBytes)
        break;
      const auto width = r < scrolled ? static_cast<int>(history[r].cells.size()) : cols;
      const int next = r + 1;
      const bool joinNext = !lines.empty() && (next < scrolled
          ? history[next].continuation
          : vterm_state_get_lineinfo(vterm_obtain_state(vt), next - scrolled)->continuation);
      auto line = lineText(r, width, true, joinNext);
      if (line.empty() && (lines.empty() || joinNext))
        continue;
      if (size >= maxBytes) {
        omitted = true;
        break;
      }
      size += line.size() + (!lines.empty() && !joinNext ? 1 : 0);
      lines.push_back({std::move(line), joinNext});
    }
    std::string out;
    out.reserve(size);
    for (auto it = lines.rbegin(); it != lines.rend(); ++it) {
      out += it->text;
      if (!it->joinNext && it + 1 != lines.rend())
        out += '\n';
    }
    if (truncated)
      *truncated = omitted || out.size() > maxBytes;
    if (out.size() > maxBytes) {
      size_t start = out.size() - maxBytes;
      while (start < out.size() && (static_cast<unsigned char>(out[start]) & 0xc0) == 0x80)
        start++;
      out.erase(0, start);
    }
    return out;
  }
  VTermScreenCell cell(int line, int col) {
    VTermScreenCell value{};
    value.width = 1;
    vterm_state_get_default_colors(vterm_obtain_state(vt), &value.fg,
                                   &value.bg);
    if (line < static_cast<int>(history.size())) {
      auto &row = history[line].cells;
      if (col < static_cast<int>(row.size()))
        value = row[col];
    } else
      vterm_screen_get_cell(
          screen, {line - static_cast<int>(history.size()), col}, &value);
    // libvterm accepts historical 5/6-byte UTF-8 as well. JNI and Android
    // accept Unicode scalar values only; retain the wide-cell sentinel.
    if (value.chars[0] != 0xffffffff)
      for (auto &cp : value.chars) {
        if (!cp)
          break;
        cp = scalar(cp);
      }
    return value;
  }
  std::vector<int32_t> frame(int scroll) {
    int rows, cols;
    vterm_get_size(vt, &rows, &cols);
    scroll =
        alternate
            ? 0
            : std::max(0, std::min(scroll, static_cast<int>(history.size())));
    std::vector<int32_t> data(8 + rows * cols * 10);
    data[0] = rows;
    data[1] = cols;
    data[2] = cursor.row;
    data[3] = cursor.col;
    data[4] = visible;
    data[5] = static_cast<int32_t>(history.size());
    data[6] = scrollTotal;
    data[7] = alternate;
    for (int r = 0; r < rows; r++)
      for (int c = 0; c < cols; c++) {
        auto cell =
            this->cell(static_cast<int>(history.size()) - scroll + r, c);
        int at = 8 + (r * cols + c) * 10;
        for (int i = 0; i < 6; i++)
          data[at + i] = cell.chars[i];
        int flags = (cell.attrs.bold ? 1 : 0) | (cell.attrs.italic ? 2 : 0) |
                    (cell.attrs.underline ? 4 : 0) |
                    (cell.attrs.strike ? 8 : 0) |
                    (cell.attrs.reverse ? 16 : 0) |
                    (VTERM_COLOR_IS_DEFAULT_BG(&cell.bg) ? 64 : 0) |
                    (cell.attrs.conceal ? 128 : 0);
        vterm_screen_convert_color_to_rgb(screen, &cell.fg);
        vterm_screen_convert_color_to_rgb(screen, &cell.bg);
        data[at + 6] = 0xff000000 | (cell.fg.rgb.red << 16) |
                       (cell.fg.rgb.green << 8) | cell.fg.rgb.blue;
        data[at + 7] = 0xff000000 | (cell.bg.rgb.red << 16) |
                       (cell.bg.rgb.green << 8) | cell.bg.rgb.blue;
        data[at + 8] = flags;
        data[at + 9] = cell.width;
      }
    return data;
  }
};
