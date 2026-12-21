(function () {
  function callHost(method, payload) {
    try {
      const raw = __hikerCallHost(method, [JSON.stringify(payload || {})]);
      if (!raw) return {};
      return typeof raw === "string" ? JSON.parse(raw) : raw;
    } catch (_) {
      return {};
    }
  }

  function defer(callback) {
    const queue = globalThis.__hikerDeferredCallbacks ||
      (globalThis.__hikerDeferredCallbacks = []);
    queue.push(function () {
      if (typeof globalThis.__hikerRunSelectorCallback === "function") {
        return globalThis.__hikerRunSelectorCallback(callback);
      }
      return callback();
    });
  }

  function finishCallback(value) {
    if (typeof value !== "string") return;
    const result = value.trim();
    if (result.indexOf("toast://") === 0) {
      __hikerCallHost("toast", [result.substring("toast://".length)]);
    } else if (result && result !== "hiker://empty") {
      __hikerCallHost("open", [result]);
    }
  }

  function deferCallback(callback) {
    if (typeof callback !== "function") return;
    defer(function () {
      finishCallback(callback());
    });
  }

  function popupHandle() {
    const handle = {
      dismiss: function () { return handle; },
      show: function () { return handle; },
      hide: function () { return handle; },
      setTitle: function () { return handle; },
      setDefaultValue: function () { return handle; },
      setHint: function () { return handle; },
      change: function () { return handle; },
      changeColumns: function () { return handle; },
      setSelectedIndex: function () { return handle; },
      updateButtonTitle: function () { return handle; },
      scrollToPosition: function () { return handle; },
      smoothScrollToPosition: function () { return handle; }
    };
    return handle;
  }

  function stringList(value) {
    if (!Array.isArray(value)) return [];
    return value.map(function (item) {
      if (item && typeof item === "object") {
        if (item.title !== undefined) return String(item.title);
        if (item.name !== undefined) return String(item.name);
      }
      return String(item == null ? "" : item);
    });
  }

  function displayLabel(value) {
    return String(value == null ? "" : value)
      .replace(/\n\n#i=\d+#/g, "")
      .replace(/<[^>]+>/g, "")
      .trim();
  }

  function selectValues(
    values,
    options,
    method,
    presentation,
    iconObjects
  ) {
    const sourceValues = Array.isArray(values) ? values : [];
    const list = stringList(values);
    const labels = list.map(displayLabel);
    const payload = {
      title: String(options && options.title || "请选择"),
      labels: labels,
      selectedIndex: Number(options && options.position),
      presentation: presentation || "dialog",
      columns: Number(options && options.columns) || 3,
      options: sourceValues.map(function (item) {
        if (item && typeof item === "object") {
          return {
            title: String(item.title || item.name || ""),
            icon: String(item.icon || item.img || item.pic_url || "")
          };
        }
        return {title: String(item == null ? "" : item), icon: ""};
      })
    };
    const inputBox = options && options.extraInputBox;
    if (inputBox && typeof inputBox === "object") {
      payload.input = {
        hint: String(inputBox.hint || ""),
        title: String(inputBox.title || ""),
        defaultValue: String(inputBox.defaultValue || "")
      };
    }
    const result = callHost(method || "hikerPopUiSelect", payload);
    const handle = popupHandle();
    handle.list = list.slice();
    if (
      result &&
      !result.cancelled &&
      Number.isInteger(result.index) &&
      result.index >= 0 &&
      result.index < list.length &&
      options &&
      typeof options.click === "function"
    ) {
      deferCallback(function () {
        var sourceItem = sourceValues[result.index];
        var callbackValue = list[result.index];
        if (
          iconObjects &&
          sourceItem &&
          typeof sourceItem === "object"
        ) {
          // hikerPop 的 Icon 选择器回调的是从 iconList 派生的
          // {icon,title,url} 对象，而不是只有标题的字符串。
          callbackValue = {
            icon: String(
              sourceItem.icon || sourceItem.img || sourceItem.pic_url || ""
            ),
            title: String(
              sourceItem.title || sourceItem.name || callbackValue || ""
            ),
            url: String(sourceItem.url || "")
          };
        }
        return options.click(callbackValue, result.index, handle);
      });
    }
    return handle;
  }

  function selectIconValues(options, presentation) {
    const list = (options && options.iconList) || [];
    return selectValues(
      list,
      options,
      "hikerPopUiSelect",
      presentation,
      true
    );
  }

  function selectCenterIcon(options) {
    return selectIconValues(options, "dialog");
  }

  function selectCenter(options) {
    return selectValues(options && options.options, options, "hikerPopUiSelect");
  }

  function selectBottom(options) {
    return selectValues(options && options.options, options, "hikerPopUiSelect");
  }

  function selectBottomResIcon(options) {
    return selectIconValues(options, "bottomIcon");
  }

  function selectBottomRes(options) {
    return selectIconValues(options, "bottomIcon");
  }

  function selectCenterMark(options) {
    return selectCenter(options);
  }

  function selectBottomMark(options) {
    return selectBottom(options);
  }

  function inputAutoRow(options) {
    const result = callHost("hikerPopUiInput", {
      title: String(options && options.title || "输入"),
      hint: String(options && options.hint || ""),
      value: String(options && options.defaultValue || "")
    });
    if (result && !result.cancelled) {
      if (options && typeof options.confirm === "function") {
        deferCallback(function () {
          return options.confirm(String(result.value || ""));
        });
      }
    } else if (options && typeof options.cancel === "function") {
      deferCallback(options.cancel);
    }
    return popupHandle();
  }

  function inputTwoRow(options) {
    const first = callHost("hikerPopUiInput", {
      title: String(options && options.title || "输入"),
      hint: String(options && options.titleHint || ""),
      value: String(options && options.titleDefault || "")
    });
    if (!first || first.cancelled) {
      if (options && typeof options.cancel === "function") {
        deferCallback(options.cancel);
      }
      return popupHandle();
    }
    const second = callHost("hikerPopUiInput", {
      title: String(options && options.title || "输入"),
      hint: String(options && options.urlHint || ""),
      value: String(options && options.urlDefault || "")
    });
    if (!second || second.cancelled) {
      if (options && typeof options.cancel === "function") {
        deferCallback(options.cancel);
      }
      return popupHandle();
    }
    if (options && typeof options.confirm === "function") {
      deferCallback(function () {
        return options.confirm(
          String(first.value || ""),
          String(second.value || "")
        );
      });
    }
    return popupHandle();
  }

  function inputConfirm(options) {
    return inputAutoRow({
      title: options && (options.title || options.content),
      hint: options && options.hint,
      defaultValue: options && options.defaultValue,
      confirm: options && options.confirm,
      cancel: options && options.cancel
    });
  }

  function IconExtraMenu(click) {
    this.click = click;
    this.create = function () { return null; };
  }

  function runOnNewThread(func) {
    return typeof func === "function" ? func() : undefined;
  }

  function ResExtraInputBox(options) {
    options = options || {};
    this.hint = String(options.hint || "");
    this.title = String(options.title || "");
    this.defaultValue = String(options.defaultValue || "");
    this.titleVisible = options.titleVisible !== false;
    this.click = options.click;
    this.onChange = options.onChange;
    this.setHint = function (value) {
      this.hint = String(value == null ? "" : value);
      return this;
    };
    this.setTitle = function (value) {
      this.title = String(value == null ? "" : value);
      return this;
    };
    this.setDefaultValue = function (value) {
      this.defaultValue = String(value == null ? "" : value);
      return this;
    };
    this.getDefaultValue = function () { return this.defaultValue; };
  }

  function FlexSection(title, buttons) {
    this.title = String(title == null ? "" : title);
    this.buttons = Array.isArray(buttons) ? buttons : [];
  }

  function FlexMenuBottom(options) {
    options = options || {};
    const sections = Array.isArray(options.sections) ? options.sections : [];
    const flat = [];
    sections.forEach(function (section, sectionIndex) {
      const buttons = Array.isArray(section && section.buttons)
        ? section.buttons
        : [];
      buttons.forEach(function (button, buttonIndex) {
        flat.push({
          title: button && typeof button === "object"
            ? String(button.title || button.name || "")
            : String(button == null ? "" : button),
          sectionIndex: sectionIndex,
          buttonIndex: buttonIndex
        });
      });
    });
    return selectValues(flat, {
      title: options.title,
      position: options.position,
      click: function (_label, index, handle) {
        if (typeof options.click !== "function") return;
        const selected = flat[index];
        options.click(selected, selected.sectionIndex, selected.buttonIndex, handle);
      }
    }, "hikerPopUiSelect");
  }
  FlexMenuBottom.FlexSection = FlexSection;

  function SettingItem(title, desc) {
    if (!(this instanceof SettingItem)) return new SettingItem(title, desc);
    this.title = title == null ? "" : String(title);
    this.desc = desc == null ? "" : String(desc);
    this.selected = typeof desc === "boolean" ? (desc ? 1 : -1) : 0;
    this.getTitle = function () { return this.title; };
    this.getDesc = function () { return this.desc; };
    this.setTitle = function (value) {
      this.title = value == null ? "" : String(value);
      return this;
    };
    this.setDesc = function (value) {
      this.desc = value == null ? "" : String(value);
      return this;
    };
    this.getSelected = function () { return this.selected; };
    this.setSelected = function (value) {
      this.selected = Number(value) || 0;
      return this;
    };
  }

  function selectBottomSettingMenu(options) {
    options = options || {};
    const items = Array.isArray(options.options) ? options.options : [];
    const labels = items.map(function (item) {
      if (!item) return "";
      if (typeof item === "object") return String(item.title || "");
      return String(item);
    });
    const selectedIndex = items.findIndex(function (item) {
      return item && typeof item.getSelected === "function" &&
        item.getSelected() === 1;
    });
    const result = callHost("hikerPopUiSelect", {
      title: String(options.title || "设置"),
      labels: labels,
      selectedIndex: selectedIndex
    });
    const handle = popupHandle();
    if (
      result &&
      !result.cancelled &&
      Number.isInteger(result.index) &&
      result.index >= 0 &&
      result.index < items.length
    ) {
      defer(function () {
        const selected = items[result.index];
        let changed = false;
        const change = function () {
          changed = true;
          if (typeof options.onChange === "function") {
            finishCallback(options.onChange(selected));
          }
        };
        if (typeof options.click === "function") {
          finishCallback(options.click(selected.title, selected, change));
        }
        if (!changed && typeof options.onChange === "function") {
          finishCallback(options.onChange(selected));
        }
        if (typeof options.onDismiss === "function") {
          finishCallback(options.onDismiss());
        }
      });
    } else if (typeof options.onDismiss === "function") {
      defer(function () { finishCallback(options.onDismiss()); });
    }
    return handle;
  }
  selectBottomSettingMenu.SettingItem = SettingItem;

  function confirm(options) {
    options = options || {};
    let accepted = false;
    try {
      accepted = __hikerCallHost("confirm", [{
        title: options.title || "请确认",
        content: options.content || "",
        confirmText: options.okTitle || options.confirmText || "确定",
        cancelText: options.cancelTitle || options.cancelText || "取消"
      }]) === true;
    } catch (_) {
      accepted = false;
    }
    const callback = accepted ? options.confirm : options.cancel;
    if (typeof callback === "function") deferCallback(callback);
    return popupHandle();
  }

  const api = {
    IconExtraMenu: IconExtraMenu,
    ResExtraInputBox: ResExtraInputBox,
    FlexMenuBottom: FlexMenuBottom,
    confirm: confirm,
    runOnNewThread: runOnNewThread,
    runOnUI: runOnNewThread,
    runOnUIThread: runOnNewThread,
    setUseStartActivity: function () { return api; },
    setNextThrottle: function () { return api; },
    canBiometric: function () { return 1; },
    checkByBiometric: function () { return 1; },
    getClipTopData: function () {
      try {
        return String(globalThis.__hikerCallHost("getClipboard", []) || "");
      } catch (_) {
        return "";
      }
    },
    scrollSmooth: function () { return popupHandle(); },
    scrollToPageTop: function () { return popupHandle(); },
    updateRecordsBottom: function () { return popupHandle(); },
    isDarkMode: function () { return false; },
    selectCenterIcon: selectCenterIcon,
    selectBottomResIcon: selectBottomResIcon,
    selectBottomRes: selectBottomRes,
    selectCenter: selectCenter,
    selectBottom: selectBottom,
    selectCenterMark: selectCenterMark,
    selectBottomMark: selectBottomMark,
    selectBottomSettingMenu: selectBottomSettingMenu,
    inputAutoRow: inputAutoRow,
    inputTwoRow: inputTwoRow,
    inputConfirm: inputConfirm
  };
  module.exports = api;
})();
