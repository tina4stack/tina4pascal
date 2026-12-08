#!/usr/bin/env python3
"""Merge library (AAR) manifests into the host app's AndroidManifest.xml.

The Gradle-free Android build (ADR-0006, ADR-0018) has no manifest merger, so
this does the part a store SDK needs: library permissions, <queries>, and the
<application> children (activities, services, receivers, meta-data) plus any
<application> attributes the app does not set itself.

  printf '%s\n' lib1/AndroidManifest.xml lib2/... \
    | python3 tools/manifest-merge.py out/AndroidManifest.xml <applicationId>

Rules (a small subset of the AGP merger, enough for pinned closures):
  * ${applicationId} is replaced with the real application id;
  * tools:* attributes are dropped, and tools:node="remove" elements skipped;
  * elements are keyed by (tag, android:name): a duplicate is not added twice,
    but its children (e.g. a service's meta-data) are merged into the first;
  * the app always wins on a conflicting <application> attribute.
Prints the highest library minSdkVersion, so the caller can raise its own.
"""
import sys
import xml.etree.ElementTree as ET

A = '{http://schemas.android.com/apk/res/android}'
T = '{http://schemas.android.com/tools}'
ET.register_namespace('android', A[1:-1])
ET.register_namespace('tools', T[1:-1])


def clean(e, app_id):
    """Drop tools:* attributes and substitute ${applicationId}, recursively."""
    for k in list(e.attrib):
        if k.startswith(T):
            del e.attrib[k]
        else:
            e.attrib[k] = e.attrib[k].replace('${applicationId}', app_id)
    for c in e:
        clean(c, app_id)
    return e


def key(e):
    return (e.tag, e.get(A + 'name'))


def merge_into(parent, child, app_id):
    """Add child to parent unless an equal-keyed element exists; then merge kids."""
    if child.get(T + 'node') == 'remove':
        return
    k = key(child)
    if k[1] is not None:
        for have in parent:
            if key(have) == k:
                for gc in list(child):
                    merge_into(have, gc, app_id)
                return
    parent.append(clean(child, app_id))


def main():
    out, app_id = sys.argv[1], sys.argv[2]
    tree = ET.parse(out)
    root = tree.getroot()
    app = root.find('application')
    if app is None:
        sys.exit('manifest-merge: host manifest has no <application>')
    queries = root.find('queries')
    min_sdk = 1
    for path in (l.strip() for l in sys.stdin if l.strip()):
        lib = ET.parse(path).getroot()
        sdk = lib.find('uses-sdk')
        if sdk is not None and sdk.get(A + 'minSdkVersion', '').isdigit():
            min_sdk = max(min_sdk, int(sdk.get(A + 'minSdkVersion')))
        for e in lib:
            if e.tag in ('uses-permission', 'uses-feature', 'permission'):
                if e.tag == 'uses-permission' and e.get(A + 'maxSdkVersion'):
                    continue   # scoped legacy permission: the app decides
                if all(key(h) != key(e) for h in root.findall(e.tag)):
                    root.insert(list(root).index(app), clean(e, app_id))
            elif e.tag == 'queries':
                if queries is None:
                    queries = ET.Element('queries')
                    root.insert(list(root).index(app), queries)
                for q in e:
                    s = ET.tostring(clean(q, app_id))
                    if all(ET.tostring(h) != s for h in queries):
                        queries.append(q)
            elif e.tag == 'application':
                for k, v in e.attrib.items():
                    if not k.startswith(T) and k not in app.attrib:
                        app.set(k, v.replace('${applicationId}', app_id))
                for c in e:
                    merge_into(app, c, app_id)
    tree.write(out, encoding='utf-8', xml_declaration=True)
    print(min_sdk)


if __name__ == '__main__':
    main()
