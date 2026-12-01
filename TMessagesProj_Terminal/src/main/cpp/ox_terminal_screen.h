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
        [](int cols, const VTermScreenCell *cells, void *u) {
          auto t = static_cast<Terminal *>(u);
          if (!t->alternate) {
            t->history.push_back(HistoryRow{
                std::vector<VTermScreenCell>(cells, cells + cols), false});
            t->scrollTotal++;
            int cap = std::min(t->historyLimit,
                               std::max(1, 250000 / std::max(cols, 1)));
            while (static_cast<int>(t->history.size()) > cap)
              t->history.pop_front();
          }
          return 1;
        },
        [](int cols, VTermScreenCell *cells, void *u) {
          auto t = static_cast<Terminal *>(u);
          if (t->history.empty())
            return 0;
          auto row = std::move(t->history.back());
          t->history.pop_back();
          memset(cells, 0, cols * sizeof(*cells));
          for (int i = 0; i < cols; i++) {
            cells[i].width = 1;
            vterm_state_get_default_colors(vterm_obtain_state(t->vt),
                                           &cells[i].fg, &cells[i].bg);
          }
          std::copy_n(row.cells.begin(),
                      std::min(cols, static_cast<int>(row.cells.size())),
                      cells);
          return 1;
        },
        [](void *u) {
          static_cast<Terminal *>(u)->history.clear();
          return 1;
        },
        [](int cols, const VTermScreenCell *cells, bool continuation, void *u) {
          auto t = static_cast<Terminal *>(u);
          if (!t->alternate) {
            t->history.push_back(
                HistoryRow{std::vector<VTermScreenCell>(cells, cells + cols),
                           continuation});
            t->scrollTotal++;
            int cap = std::min(t->historyLimit,
                               std::max(1, 250000 / std::max(cols, 1)));
            while (static_cast<int>(t->history.size()) > cap)
              t->history.pop_front();
          }
          return 1;
        }};
    vterm_screen_set_callbacks(screen, &callbacks, this);
    vterm_screen_callbacks_has_pushline4(screen);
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
    int oldRows, oldCols;
    vterm_get_size(vt, &oldRows, &oldCols);
    if (oldCols != cols) {
      std::deque<HistoryRow> reflowed;
      VTermScreenCell blank{};
      blank.width = 1;
      vterm_state_get_default_colors(vterm_obtain_state(vt), &blank.fg,
                                     &blank.bg);
      size_t idx = 0;
      while (idx < history.size()) {
        std::vector<VTermScreenCell> logical;
        bool startCont = history[idx].continuation;
        do {
          const auto &seg = history[idx].cells;
          bool nextContinues =
              (idx + 1 < history.size() && history[idx + 1].continuation);
          size_t end = seg.size();
          if (!nextContinues) {
            while (end && seg[end - 1].chars[0] == 0)
              end--;
          }
          for (size_t i = 0; i < end; i++)
            logical.push_back(seg[i]);
          idx++;
        } while (idx < history.size() && history[idx].continuation);
        std::vector<VTermScreenCell> current(cols, blank);
        int col = 0;
        bool cont = startCont;
        for (size_t i = 0; i < logical.size(); i++) {
          if (logical[i].chars[0] == 0xffffffff)
            continue;
          int width = logical[i].width == 2 ? 2 : 1;
          if (col + width > cols) {
            reflowed.push_back(HistoryRow{std::move(current), cont});
            current.assign(cols, blank);
            col = 0;
            cont = true;
          }
          current[col] = logical[i];
          col++;
          if (width == 2) {
            current[col] = i + 1 < logical.size() ? logical[i + 1] : blank;
            current[col].chars[0] = 0xffffffff;
            current[col].width = 0;
            col++;
          }
        }
        reflowed.push_back(HistoryRow{std::move(current), cont});
      }
      history.swap(reflowed);
      int cap = std::min(historyLimit, std::max(1, 250000 / cols));
      while (static_cast<int>(history.size()) > cap)
        history.pop_front();
    }
    vterm_set_size(vt, rows, cols);
    vterm_screen_flush_damage(screen);
  }
  std::string lineText(int row, int width, bool maskConcealed = false) {
    std::string line;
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
    while (!line.empty() && line.back() == ' ')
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
  std::string historyText(size_t maxBytes) {
    int rows, cols;
    vterm_get_size(vt, &rows, &cols);
    const int scrolled = static_cast<int>(history.size());
    const int end = scrolled + (alternate ? 0 : rows);
    std::vector<std::string> lines;
    size_t size = 0;
    for (int r = end - 1; r >= 0 && size < maxBytes; r--) {
      const auto width = r < scrolled ? static_cast<int>(history[r].cells.size()) : cols;
      auto line = lineText(r, width, true);
      if (line.empty() && lines.empty())
        continue;
      size += line.size() + (lines.empty() ? 0 : 1);
      lines.push_back(std::move(line));
    }
    std::string out;
    out.reserve(size);
    for (auto it = lines.rbegin(); it != lines.rend(); ++it) {
      if (it != lines.rbegin())
        out += '\n';
      out += *it;
    }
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
