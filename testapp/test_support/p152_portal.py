"""Answers the desktop portal's question "may this app use the camera?", for ci_p152_linux.zsh.

    python3 -I p152_portal.py yes|no

xdg-desktop-portal itself is the real one; it asks a desktop's own backend to show the question
(org.freedesktop.impl.portal.Access), and CI has no desktop. Each question is printed.

代替桌面回答 portal 的問題「這個 app 可以使用相機嗎？」,供 ci_p152_linux.zsh 使用。xdg-desktop-portal 本身是真的；它會請桌面自己的 backend 顯示問題(org.freedesktop.impl.portal.Access),
而 CI 沒有桌面。每個問題都會印出。
"""
import sys

from gi.repository import Gio, GLib

INTERFACE = """<node><interface name="org.freedesktop.impl.portal.Access"><method name="AccessDialog">
<arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/>
<arg type="s" name="parent_window" direction="in"/><arg type="s" name="title" direction="in"/>
<arg type="s" name="subtitle" direction="in"/><arg type="s" name="body" direction="in"/>
<arg type="a{sv}" name="options" direction="in"/><arg type="u" name="response" direction="out"/>
<arg type="a{sv}" name="results" direction="out"/></method></interface></node>"""
RESPONSE = {"yes": 0, "no": 1}[sys.argv[1]]


def asked(_connection, _sender, _path, _interface, _method, arguments, invocation):
    print(f"asked: {arguments[3]} {arguments[4]} -> {sys.argv[1]}", flush=True)
    invocation.return_value(GLib.Variant("(ua{sv})", (RESPONSE, {})))


def connected(connection, _name):
    connection.register_object("/org/freedesktop/portal/desktop",
                               Gio.DBusNodeInfo.new_for_xml(INTERFACE).interfaces[0], asked, None, None)


Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.impl.portal.desktop.scui", Gio.BusNameOwnerFlags.NONE,
                 connected, lambda *_: print("ready", flush=True), lambda *_: sys.exit("no name"))
GLib.MainLoop().run()
