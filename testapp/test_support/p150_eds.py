#!/usr/bin/env python3
"""Puts the invented contacts of a vCard file into Evolution Data Server's own address book.

    python3 -I testapp/test_support/p150_eds.py testapp/test_support/p150_contacts.vcf

For CI only, on a throwaway session. Needs python3-gi, gir1.2-ebook-1.2 and evolution-data-server.

把 vCard 檔中虛構的聯絡人放進 Evolution Data Server 自己的通訊錄。僅供 CI 在用完即丟的 session 中使用。
"""
import re
import sys

import gi

gi.require_version("EBook", "1.2")
gi.require_version("EBookContacts", "1.2")
gi.require_version("EDataServer", "1.2")
from gi.repository import EBook, EBookContacts, EDataServer  # noqa: E402

registry = EDataServer.SourceRegistry.new_sync(None)
client = EBook.BookClient.connect_sync(registry.ref_builtin_address_book(), 10, None)
text = open(sys.argv[1], encoding="utf-8").read()
for card in re.findall(r"BEGIN:VCARD.*?END:VCARD", text, re.S):
    contact = EBookContacts.Contact.new_from_vcard(card)
    print("added", client.add_contact_sync(contact, EBookContacts.BookOperationFlags.NONE, None))
