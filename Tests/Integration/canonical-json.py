#!/usr/bin/python3
import json
import sys


with open(sys.argv[1], encoding="utf-8") as source:
    value = json.load(source)


def normalize(item):
    if not isinstance(item, dict):
        return item
    configuration = item.get("configuration")
    if isinstance(configuration, dict):
        labels = configuration.get("labels")
        if isinstance(labels, dict) and labels.get(
            "com.apple.container.resource.role"
        ) == "builtin":
            configuration = dict(configuration)
            configuration.pop("creationDate", None)
            item = dict(item)
            item["configuration"] = configuration
    return item


if isinstance(value, list):
    value = [normalize(item) for item in value]
    value = sorted(value, key=lambda item: json.dumps(item, sort_keys=True))

with open(sys.argv[2], "w", encoding="utf-8") as destination:
    json.dump(value, destination, separators=(",", ":"), sort_keys=True)
    destination.write("\n")
