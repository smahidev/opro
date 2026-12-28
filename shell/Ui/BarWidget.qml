import QtQuick

Item {
  id: root

  property string moduleName: ""
  property var bar: null
  property bool vertical: !!(bar && bar.vertical)
  property var config: ({})

  function setting(key, fallback) {
    if (config && config[key] !== undefined && config[key] !== null) {
      return config[key]
    }
    return fallback
  }
}
