#!/usr/bin/env python3
"""Authenticated SMB2/3 roundtrip; password via prompt, never argv/logs."""
import argparse
import getpass
import uuid
import smbclient

parser = argparse.ArgumentParser()
parser.add_argument('host')
args = parser.parse_args()
password = getpass.getpass('SMB root password: ')
smbclient.register_session(args.host, username='root', password=password)
base = rf'\\{args.host}\screenshots'
path = base + '\\' + 'histb-samba-probe-' + uuid.uuid4().hex + '.txt'
data = b'HiSTB Samba authenticated SMB roundtrip\n'
created = False
try:
    with smbclient.open_file(path, mode='xb') as stream:
        created = True
        stream.write(data)
    with smbclient.open_file(path, mode='rb') as stream:
        assert stream.read() == data
    print('PASS: authenticated SMB write/read roundtrip')
finally:
    # Remove only the exact newly created probe file, never an existing file.
    if created:
        smbclient.remove(path)
    smbclient.reset_connection_cache()
