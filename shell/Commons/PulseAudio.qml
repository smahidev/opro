pragma Singleton

import QtQuick

QtObject {
  id: root
  property string defaultPort: ""
  property var ports: []
}
