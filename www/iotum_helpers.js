var exec = require('cordova/exec');

var audioIdPrefix = Math.random().toString(36).slice(2) + ':';
var nextAudioId = 0;
var nextNavigationWatcherId = 0;

function validateAudioVolume(volume) {
	if (!Number.isFinite(volume) || volume < 0 || volume > 1) {
		throw new RangeError('Audio volume must be between 0 and 1');
	}
}

exports.playAudio = function (url, volume, onEvent, onError) {
	if (typeof onEvent !== 'function' || typeof onError !== 'function') {
		throw new TypeError('Audio playback requires event and error callbacks');
	}
	validateAudioVolume(volume);
	var id = audioIdPrefix + nextAudioId++;
	var released = false;

	exec(function (event) {
		if (!released) {
			released = event === 'ended' || event === 'replaced';
			onEvent(event);
		}
	}, function (error) {
		if (!released) {
			released = true;
			onError(error);
		}
	}, 'IotumHelper', 'startAudio', [id, url, volume]);

	return {
		pause: function () {
			if (!released) exec(null, null, 'IotumHelper', 'pauseAudio', [id]);
		},
		resume: function () {
			if (!released) exec(null, null, 'IotumHelper', 'resumeAudio', [id]);
		},
		setVolume: function (volume) {
			if (!released) {
				validateAudioVolume(volume);
				exec(null, null, 'IotumHelper', 'setAudioVolume', [id, volume]);
			}
		},
		release: function () {
			if (!released) {
				released = true;
				exec(null, null, 'IotumHelper', 'releaseAudio', [id]);
			}
		},
	};
};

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

exports.watchBottomButtonNavigation = function (onChange, onError) {
	if (typeof onChange !== 'function' || typeof onError !== 'function') {
		throw new TypeError('Navigation watching requires change and error callbacks');
	}
	if (cordova.platformId !== 'android') {
		onChange(false);
		return function () {};
	}

	var id = String(nextNavigationWatcherId++);
	var active = true;
	exec(function (hasBottomButtons) {
		if (active) onChange(hasBottomButtons);
	}, function (error) {
		if (active) {
			active = false;
			onError(error);
		}
	}, 'IotumHelper', 'watchBottomButtonNavigation', [id]);

	return function () {
		if (active) {
			active = false;
			exec(null, null, 'IotumHelper', 'unwatchBottomButtonNavigation', [id]);
		}
	};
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
