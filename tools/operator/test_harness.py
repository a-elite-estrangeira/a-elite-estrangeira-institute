import base64
import importlib.util
import io
import json
import os
import pathlib
import re
import sys
import tempfile
import unittest
from unittest import mock

HERE = pathlib.Path(__file__).parent


def load(name):
    spec = importlib.util.spec_from_file_location(name, HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


server = load("operator_server")
cdp = load("cdp")
catalog = load("element_catalog")
navigation = load("navigation")
database_oracle = load("database_oracle")
database_records = load("database_records")
