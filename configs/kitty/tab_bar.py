import os
import re
import socket

from kitty.boss import get_boss
from kitty.fast_data_types import truncate_point_for_length, wcswidth
from kitty.tab_bar import as_rgb
from kitty.utils import path_from_osc7_url

RED = as_rgb(0xFF6961)
LONGEST = 40
INTERRUPTED = 130  # ctrl+c, not a failure

HOST = socket.gethostname()
HOME = os.path.expanduser('~')


def dimmed(fg, bg):
    mix = (round(((fg >> n & 255) * 65 + (bg >> n & 255) * 35) / 100) << n for n in (16, 8, 0))
    return as_rgb(sum(mix))


def cut(text, width):
    if wcswidth(text) <= width:
        return text
    return text[: truncate_point_for_length(text, max(0, width - 1))] + '…'


def shorten(path, width):
    parts = path.split('/')
    for i in range(1, len(parts) - 1):
        if len('/'.join(parts)) <= width:
            break
        parts[i] = parts[i][:1]
    return cut('/'.join(parts), width)


class Item:
    def __init__(self, tab, is_active):
        self.is_active = is_active
        self.path = self.name = self.command = self.program = ''
        self.failed = False
        group = tab.windows.active_group
        # The window itself, not a pager or hints overlay on top of it.
        window = group and get_boss().window_id_map.get(group.main_window_id)
        if window:
            self.read(window)
        if tab.name:
            self.path = self.name = tab.name

    def read(self, window):
        url = window.screen.last_reported_cwd or b''
        if isinstance(url, bytes):
            url = url.decode('utf-8', 'replace')
        if url:
            path, host = path_from_osc7_url(url), url.split('/')[2]
        else:
            path, host = window.cwd_of_child or '', HOST
        remote = host not in ('', 'localhost', HOST)
        home = r'/home/[^/]+|/root' if remote else re.escape(HOME)
        path = re.sub(rf'^({home})(?=/|$)', '~', path)
        self.path = f'{host}:{path}' if remote else path
        self.name = host if remote else os.path.basename(path) or path

        running = window.last_cmd_output_start_time != 0
        self.failed = not running and window.last_cmd_exit_status not in (0, INTERRUPTED)
        if running or self.failed:
            self.command = ' '.join(window.last_cmd_cmdline.split())
            words = self.command.removeprefix('sudo ').split()
            self.program = os.path.basename(words[0]) if words else ''

    def texts(self, full_path, command, others, width):
        """The tab's name, the command shown after it, and the mark of a failed one."""
        if self.is_active:
            name = shorten(self.path, LONGEST) if full_path else cut(self.name, width)
            shown = {'full': cut(self.command, LONGEST), 'program': self.program}.get(command, '')
        else:
            name = cut(self.name, width)
            shown = self.program if others else ''
        mark = ' ×' if self.failed and self.is_active else ''
        return f' {name}', f'  {shown}' if shown else '', f'{mark} '


def layout(items, columns):
    """Shrink in steps: the other tabs' programs, the active command, its path, then names."""
    steps = [
        (True, 'full', True, 99),
        (True, 'full', False, 99),
        (True, 'program', False, 99),
        (False, 'program', False, 99),
        *((False, '', False, width) for width in range(20, 0, -1)),
    ]
    for step in steps:
        texts = [item.texts(*step) for item in items]
        # One cell for each tab's slanted edge, and one that kitty keeps in reserve.
        if sum(wcswidth(''.join(parts)) + 2 for parts in texts) <= columns:
            break
    return texts


drawn = {}


def draw_tab(draw_data, screen, tab, before, max_tab_length, index, is_last, extra_data):
    background = screen.cursor.bg
    this = get_boss().tab_for_id(tab.tab_id)
    if this is None:  # the + shown while dragging a window
        name, command, mark, failed = f' {tab.title}', '', ' ', False
    else:
        # Every tab's width depends on the others, so the first one lays out the line.
        if index == 1:
            manager = this.tab_manager_ref()
            tabs = list(manager.tabs_to_be_shown_in_tab_bar)
            items = [Item(t, t is manager.active_tab) for t in tabs]
            drawn.clear()
            for t, item, texts in zip(tabs, items, layout(items, screen.columns)):
                drawn[t.id] = (*texts, item.failed)
        name, command, mark, failed = drawn[tab.tab_id]

    if failed and not tab.is_active:
        screen.cursor.fg = RED
    screen.draw(name)
    if not tab.is_active and not failed:
        screen.cursor.fg = dimmed(draw_data.tab_fg(tab), draw_data.tab_bg(tab))
    screen.draw(command)
    screen.cursor.bold = True
    screen.draw(mark)
    screen.cursor.bold = False

    following = extra_data.next_tab
    screen.cursor.fg = background
    screen.cursor.bg = as_rgb(draw_data.tab_bg(following) if following else int(draw_data.default_bg))
    screen.draw('\ue0bc')
    return screen.cursor.x
