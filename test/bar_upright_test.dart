// SPDX-License-Identifier: GPL-3.0-only
import 'package:denial_flutter_sdk/panels.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bar_checks.dart';
import 'fakes.dart';

void main() {
  setUpAll(loadFonts);
  testSide(PanelEdge.left);
  testSide(PanelEdge.right);
}
