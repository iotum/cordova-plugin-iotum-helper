const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

function loadHelpers(exec, platformId = 'android') {
    const context = {
        exports: {},
        cordova: { platformId },
        require: function (name) {
            assert.equal(name, 'cordova/exec');
            return exec;
        }
    };
    const source = fs.readFileSync(path.join(__dirname, '../www/iotum_helpers.js'), 'utf8');
    vm.runInNewContext(source, context);
    return context.exports;
}

test('moveToBackground forwards callbacks and invokes the native action', function () {
    const success = function () {};
    const error = function () {};
    let calls = 0;
    const helpers = loadHelpers(function (onSuccess, onError, service, nativeAction, args) {
        calls += 1;
        assert.equal(onSuccess, success);
        assert.equal(onError, error);
        assert.equal(service, 'IotumHelper');
        assert.equal(nativeAction, 'moveToBackground');
        assert.equal(Array.isArray(args), true);
        assert.equal(args.length, 0);
    });

    helpers.moveToBackground(success, error);
    assert.equal(calls, 1);
});

test('bottom navigation watchers receive updates and unsubscribe independently', function () {
    const calls = [];
    const values = [];
    const helpers = loadHelpers((success, error, service, action, args) => {
        assert.equal(service, 'IotumHelper');
        calls.push({ success, action, id: args[0] });
    });

    const stopFirst = helpers.watchBottomButtonNavigation(value => values.push(value), assert.fail);
    const stopSecond = helpers.watchBottomButtonNavigation(value => values.push(value), assert.fail);
    const [first, second] = calls;
    assert.notEqual(first.id, second.id);
    first.success(true);
    first.success(false);
    stopFirst();
    stopFirst();
    first.success(true);
    second.success(true);
    stopSecond();

    assert.deepEqual(values, [true, false, true]);
    assert.deepEqual(calls.map(({ action, id }) => [action, id]), [
        ['watchBottomButtonNavigation', first.id],
        ['watchBottomButtonNavigation', second.id],
        ['unwatchBottomButtonNavigation', first.id],
        ['unwatchBottomButtonNavigation', second.id]
    ]);
});

test('bottom navigation watching reports false without a native call on iOS', function () {
    const values = [];
    const helpers = loadHelpers(assert.fail, 'ios');
    const stop = helpers.watchBottomButtonNavigation(value => values.push(value), assert.fail);
    stop();
    assert.deepEqual(values, [false]);
});

const audioUrl = 'https://example.com/track.mp3';

test('playAudio controls only its own player and releases it once', function () {
    const calls = [];
    const events = [];
    const helpers = loadHelpers((success, error, service, action, args) => {
        assert.equal(service, 'IotumHelper');
        calls.push({ success, error, action, args: Array.from(args) });
    });

    const first = helpers.playAudio(audioUrl, 0.5, event => events.push(event), assert.fail);
    const second = helpers.playAudio(audioUrl, 1, assert.fail, assert.fail);
    const [firstStart, secondStart] = calls;
    const [firstId] = firstStart.args;
    const [secondId] = secondStart.args;
    assert.notEqual(firstId, secondId);
    assert.deepEqual(firstStart.args, [firstId, audioUrl, 0.5]);
    firstStart.success('playing');
    firstStart.success('replaced');
    first.release();
    first.setVolume(0.25);

    second.setVolume(0);
    second.pause();
    second.resume();
    second.release();
    second.release();
    secondStart.success('playing');
    secondStart.error('A late native error');

    assert.deepEqual(events, ['playing', 'replaced']);
    assert.deepEqual(calls.map(({ action }) => action), [
        'startAudio', 'startAudio', 'setAudioVolume', 'pauseAudio', 'resumeAudio', 'releaseAudio'
    ]);
    assert.deepEqual(calls.slice(2).map(({ args }) => args), [
        [secondId, 0], [secondId], [secondId], [secondId]
    ]);
});

test('playAudio ends the handle on completion or error', function () {
    const calls = [];
    const outcomes = [];
    const helpers = loadHelpers((success, error, service, action) => {
        assert.equal(action, 'startAudio');
        calls.push({ success, error });
    });

    const ended = helpers.playAudio(audioUrl, 0.5, event => outcomes.push(event), assert.fail);
    calls[0].success('ended');
    calls[0].success('playing');
    ended.resume();
    ended.release();

    const failed = helpers.playAudio(audioUrl, 0.5, assert.fail, error => outcomes.push(error));
    calls[1].error('Unable to load audio');
    calls[1].error('A late native error');
    failed.release();
    assert.deepEqual(outcomes, ['ended', 'Unable to load audio']);
});

test('playAudio rejects invalid volume without sending a command', function () {
    const actions = [];
    const helpers = loadHelpers((success, error, service, action) => actions.push(action));
    assert.throws(() => helpers.playAudio(audioUrl, -0.5, assert.fail, assert.fail), /between 0 and 1/);
    const player = helpers.playAudio(audioUrl, 0, assert.fail, assert.fail);
    assert.throws(() => player.setVolume(NaN), /between 0 and 1/);
    assert.throws(() => player.setVolume(1.5), /between 0 and 1/);
    assert.deepEqual(actions, ['startAudio']);
});

for (const action of ['getFocusStatus', 'requestFocusStatusAuthorization']) {
    test(action + ' forwards callbacks and invokes the matching native action', function () {
        const success = function () {};
        const error = function () {};
        let calls = 0;
        const helpers = loadHelpers(function (onSuccess, onError, service, nativeAction, args) {
            calls += 1;
            assert.equal(onSuccess, success);
            assert.equal(onError, error);
            assert.equal(service, 'IotumHelper');
            assert.equal(nativeAction, action);
            assert.equal(Array.isArray(args), true);
            assert.equal(args.length, 0);
        });

        helpers[action](success, error);
        assert.equal(calls, 1);
    });

    for (const isFocused of [true, false, null]) {
        test(action + ' passes through isFocused=' + isFocused, function () {
            const status = { supported: true, authorizationStatus: 'authorized', isFocused };
            const helpers = loadHelpers(function (success) {
                success(status);
            });

            helpers[action](function (result) {
                assert.equal(result, status);
                assert.equal(result.isFocused, isFocused);
            });
        });
    }

    test(action + ' forwards native errors', function () {
        const failure = 'Invalid action';
        const helpers = loadHelpers(function (success, error) {
            error(failure);
        });

        helpers[action](assert.fail, function (result) {
            assert.equal(result, failure);
        });
    });

    for (const status of [
        { supported: false, authorizationStatus: 'unavailable', isFocused: null },
        { supported: true, authorizationStatus: 'unavailable', isFocused: null }
    ]) {
        test(action + ' preserves unavailable status with supported=' + status.supported, function () {
            const helpers = loadHelpers(function (success) {
                success(status);
            });

            helpers[action](function (result) {
                assert.equal(result, status);
                assert.equal(result.supported, status.supported);
                assert.equal(result.authorizationStatus, 'unavailable');
                assert.equal(result.isFocused, null);
            }, assert.fail);
        });
    }
}