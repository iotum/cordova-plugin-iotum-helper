var exec = require('cordova/exec');

exports.getFocusStatus = function (success, error) {
	exec(success, error, 'IotumHelper', 'getFocusStatus', []);
};

exports.requestFocusStatusAuthorization = function (success, error) {
	exec(success, error, 'IotumHelper', 'requestFocusStatusAuthorization', []);
};

exports.setAppBackgroundColor = function (argb) {
	exec(null, null, 'IotumHelper', 'setAppBackgroundColor', [argb]);
};

exports.hideKeyboardAccessoryBar = function (hide) {
	exec(null, null, 'IotumHelper', 'hideKeyboardAccessoryBar', [hide]);
};

exports.moveToBackground = function (success, error) {
	exec(success, error, 'IotumHelper', 'moveToBackground', []);
};

exports.log = function (message) {
	exec(null, null, "IotumHelper", "log", [message]);
}

var keyboard = Object.freeze({
	fireOnShow: function (height) {
		keyboard.isVisible = true;
		cordova.fireWindowEvent('keyboardDidShow', { height });
	},

	fireOnHide: function () {
		keyboard.isVisible = false;
		cordova.fireWindowEvent('keyboardDidHide');
	},

	isVisible: false,
});

exports.Keyboard = keyboard;
