%% AUDITORY DISCRIMINATION
clear
close all

cfg.nTrials         = 500;         % number of trials to collect (multiple of 7 = perfectly balanced conditions)
cfg.clickRate       = 20;           % clicks per second (ISI = 1/clickRate)
cfg.clickTotal      = 8;            % total number of clicks
cfg.nFirstRandom    = 2;            % first N clicks: each one assigned randomly (and independently) to L or R
cfg.deltaAll        = [-6 -4 -2 0 2 4 6]; % L-R click difference among the REMAINING clicks (clickTotal - nFirstRandom = 6)
                                          % +6 = 6 left/0 right ... 0 = 3/3 ... -6 = 0 left/6 right
cfg.clickDur        = 0.030;        % duration of each click, in seconds (30 ms)
cfg.clickFreq       = 2000;         % Hz, carrier frequency of the click "pip"
cfg.respTimeout     = 0.9;          % seconds allowed to reach a circle after audio ends
cfg.minVelocity     = 3;            % min. mean speed in pixels per sample, computed over 10 samples
cfg.velGraceSamples = 11;           % no velocity check before this many samples (~330 ms at 60 Hz)
cfg.allowEarlyResponse = true;      % true: a circle can be reached while the clicks are still playing
cfg.mouseSampleDT   = 1/60;         % seconds between trajectory samples (~60 Hz)
cfg.feedbackOn      = true;         % show "Correct" / "Incorrect" after each response
cfg.feedbackDur     = 0.6;          % seconds feedback is shown
cfg.circleRadius    = 50;           % pixels, radius of response circles
cfg.circleColor     = [200 200 200];
cfg.startBoxSize    = 30;           % pixels, half-width of the start-position square marker
cfg.bgColor         = [0 0 0];
cfg.textColor       = [255 255 255];
cfg.fs              = 48000;        % audio sampling rate, Hz
cfg.skipSyncTests   = 1;            % set to 0 for real data collection / timing-critical use
%% ================================================

subjID = input('Enter subject ID: ', 's');
if isempty(subjID); subjID = 'test'; end
stamp = datestr(now, 'yyyymmdd_HHMMSS');

screenFolder = 'image task';
resultsFolder = 'results - auditory discrimination task';
if ~exist(resultsFolder, 'dir'); mkdir(resultsFolder); end
if ~exist(screenFolder, 'dir');  mkdir(screenFolder);  end

outPath     = fullfile(resultsFolder, sprintf('data_%s_%s.csv', subjID, stamp));
trajCsvFile = fullfile(resultsFolder, sprintf('trajectories_%s_%s.csv', subjID, stamp));
matPath     = fullfile(resultsFolder, sprintf('trajectories_%s_%s.mat', subjID, stamp));

% Preallocate trial-level results (all fields are declared here, in the order they are logged)
results = struct('trial', {}, 'correctSide', {}, 'nLeft', {}, 'nRight', {}, ...
                  'response', {}, 'accuracy', {}, 'MT', {}, ...
                 'trainDur', {}, 'L_minus_R', {}, 'delta', {}, 'first2', {}, 'click_seq',{}, 'status', {}, 'valid', {}, 'clickRate',{},'respTimeMax',{});
allTrajectories = cell(1, cfg.nTrials); % each cell: Nx3 [time_s, x_pix, y_pix]; time 0 = audio onset

trajFid = -1;

try
    %% ---- Setup ----
    PsychDefaultSetup(2);
    KbName('UnifyKeyNames');
    Screen('Preference', 'SkipSyncTests', cfg.skipSyncTests);

    screens = Screen('Screens');
    screenNumber = max(screens);
    [win, winRect] = PsychImaging('OpenWindow', screenNumber, cfg.bgColor);

    [screenXpix, screenYpix] = Screen('WindowSize', win);
    [xC, yC] = RectCenter(winRect);
    Screen('TextSize', win, 30);
    Screen('TextFont', win, 'Arial');
    ListenChar(2);
    % Cursor stays visible throughout: this is a reaching task, the
    % participant needs continuous visual feedback of cursor position.

    % Response circle centers: upper-left quadrant / upper-right quadrant
    posLeft  = [screenXpix * 0.25, screenYpix * 0.25];
    posRight = [screenXpix * 0.75, screenYpix * 0.25];
    r = cfg.circleRadius;
    rectLeft  = CenterRectOnPoint([0 0 2*r 2*r], posLeft(1),  posLeft(2));
    rectRight = CenterRectOnPoint([0 0 2*r 2*r], posRight(1), posRight(2));

    % Start position for the cursor: bottom-center of the screen
    startPos = [screenXpix * 0.5, screenYpix * 0.9];
    sb = cfg.startBoxSize;
    startRect = CenterRectOnPoint([0 0 2*sb 2*sb], startPos(1), startPos(2));

    %% ---- Audio setup ----
    InitializePsychSound(1)
    % master device runs continuously, so the hardware never has to wake up
    pamaster = PsychPortAudio('Open', [], 1+8, 1, cfg.fs, 2);
    PsychPortAudio('Start', pamaster, 0, 0, 1);      % repetitions = 0: run until stopped
    % slave device used for the trial sounds
    pahandle = PsychPortAudio('OpenSlave', pamaster, 1, 2);

    %% ---- Trajectory CSV file ----
    trajFid = fopen(trajCsvFile, 'w');
    fprintf(trajFid, 'trial,time_s,x_pix,y_pix\n');

    %% Trials setup
    % 1) Randomized (and balanced) list of trial types: every value of deltaAll
    %    appears equally often (+/- 1 if nTrials is not a multiple of 7), in shuffled order.
    nDeltas   = numel(cfg.deltaAll);
    deltaList = repmat(cfg.deltaAll, 1, ceil(cfg.nTrials / nDeltas));
    deltaList = deltaList(randperm(numel(deltaList)));
    deltaList = deltaList(1:cfg.nTrials);

    % 2) For every trial, build the full click sequence (1 = left, 2 = right)
    %    trialList columns: [seq(1:clickTotal)  correctSide  delta]
    trialList = zeros(cfg.nTrials, cfg.clickTotal + 2);
    for k = 1:cfg.nTrials
        [seq, correctSide] = generateTrial(deltaList(k), cfg.clickTotal, ...
                                           cfg.nFirstRandom);
        trialList(k,:) = [seq correctSide deltaList(k)];
    end

    %% ---- Instructions ----
    instrText = [ ...
        'TASCA DE DISCRIMINACIÓ AUDITIVA\n\n' ...
        'En cada assaig sentiràs un únic flux de clics reproduït pels\n' ...
        'auriculars, que va saltant entre l''orella ESQUERRA i l''orella\n' ...
        'DRETA.\n\n' ...
        'Una orella sempre acabarà rebent MÉS clics en total.\n\n' ...
        'La teva tasca és decidir quina orella ha rebut el MAJOR nombre de clics i\n' ...
        'MOURE EL CURSOR DEL RATOLÍ per tocar el cercle corresponent tan ràpid i\n' ...
        'amb tanta precisió com puguis.\n\n' ...
        'L''orella esquerra ha rebut més clics -> arriba al cercle de DALT A L''ESQUERRA.\n' ...
        'L''orella dreta ha rebut més clics -> arriba al cercle de DALT A LA DRETA.\n\n' ...
        'Cada assaig començarà tan bon punt surtis del quadrat inicial.\n\n', ...
        'Prem ESPAI per començar.'];
    DrawFormattedText(win, instrText, 'center', 'center', cfg.textColor);
    Screen('Flip', win);
    WaitForSpecificKey('space');

    %% ---- Trial loop ----
    % Response screen: reset cursor again, draw the two circles
    Screen('TextSize', win, 50);

    Screen('FrameRect', win, cfg.textColor, startRect, 2);
    Screen('FillOval', win, cfg.circleColor, rectLeft);
    Screen('FillOval', win, cfg.circleColor, rectRight);
    Screen('Flip', win, 0, 1)

    SetMouse(startPos(1), startPos(2), win)

    attempt   = 0;
    preloaded = false;

    while attempt < cfg.nTrials || preloaded

        % ESC aborts the experiment; the data is saved in the catch block below
        CheckEscape();

        if ~preloaded

            PsychPortAudio('Stop', pahandle, 1)

            attempt     = attempt + 1;
            seq         = trialList(attempt, 1:cfg.clickTotal);
            correctSide = trialList(attempt, cfg.clickTotal + 1);
            delta       = trialList(attempt, cfg.clickTotal + 2);   % L-R among the clicks after the first 2
            nLeft       = sum(seq == 1);                            % totals over all clicks
            nRight      = sum(seq == 2);

            % prepare the audio
            stereoBuffer = BuildInterleavedClickTrain(seq, cfg.clickRate, ...
                                     cfg.clickDur, cfg.clickFreq, cfg.fs);
            PsychPortAudio('FillBuffer', pahandle, stereoBuffer);

            trainDurSec = size(stereoBuffer, 2) / cfg.fs;
            preloaded = true;
        end

        [x, y, buttons] = GetMouse;

        if max(abs(x - startPos(1)), abs(y - startPos(2))) > cfg.startBoxSize

            % Audio starts inside TrackReach; the mouse is sampled DURING the audio
            [respSide, MT, traj, status] = TrackReach(win, posLeft, posRight, r, ...
                                                      trainDurSec, pahandle, cfg);
            abortNow = strcmp(status, 'aborted');   % ESC pressed during the reach

            % ---- Score the trial and decide whether it counts ----
            switch status
                case 'ok'
                    acc   = double(respSide == correctSide);
                    valid = 1;
                    if acc == 1
                        fbStr = 'Correcte';
                    else
                        fbStr = 'Incorrecte';
                    end
                case 'not finished'
                    acc   = NaN;
                    valid = 0;
                    fbStr = 'NO T''AURIS';   
                case 'aborted'   % ESC mid-trial: keep what was recorded, don't repeat the trial
                    acc   = NaN;
                    valid = 0;
                    fbStr = '';
                otherwise % 'timeout'
                    acc   = NaN;
                    valid = 0;
                    fbStr = 'Massa lent!'; 
            end

            % ---- Feedback (write it, then erase it) ----
            if cfg.feedbackOn && ~abortNow
                screenRect = Screen('Rect', win);
                color = cfg.textColor;
                if strcmp(fbStr, 'NO T''AURIS')
                    color = [255 0 0];
                end
                [~, ~, boundsText] = DrawFormattedText(win, fbStr, 'center', screenYpix*0.2, color, [], [], [], [], [], screenRect);
                Screen('Flip', win, 0, 1);
                if WaitSecsOrEsc(cfg.feedbackDur)   % true if ESC was pressed meanwhile
                    abortNow = true;                % finish logging this trial, then abort
                end

                padding = 10;
                coveredText = InsetRect(boundsText, -padding, -padding);
                Screen('FillRect', win, cfg.bgColor, coveredText)
                Screen('Flip', win, 0, 1)
            end

            % ---- Log trial-level data ----
            results(attempt).trial       = attempt;
            results(attempt).correctSide = SideLabel(correctSide);
            results(attempt).nLeft       = nLeft;                 % total over all 8 clicks
            results(attempt).nRight      = nRight;                % total over all 8 clicks
            results(attempt).response    = SideLabel(respSide);   % 'none' if no circle was reached
            results(attempt).accuracy    = acc;                   % NaN if no circle was reached
            results(attempt).MT          = MT;                    % s from audio onset to circle (NaN if none)
            results(attempt).trainDur    = trainDurSec;           % MT - trainDur = time after audio end
            results(attempt).L_minus_R   = nLeft - nRight;        % total L-R over all 8 clicks
            results(attempt).delta       = delta;                 % L-R over clicks 3-8 only (the manipulated delta)
            results(attempt).first2      = char('L' * (seq(1:cfg.nFirstRandom) == 1) + 'R' * (seq(1:cfg.nFirstRandom) == 2));
            results(attempt).click_seq   = char('L' * (seq == 1) + 'R' * (seq == 2));
            results(attempt).status      = status;
            results(attempt).valid       = valid;
            results(attempt).clickRate   = cfg.clickRate;
            results(attempt).respTimeMax = cfg.respTimeout;

            % ---- Store + write out full trajectory for this trial ----
            allTrajectories{attempt} = traj;
            if ~isempty(traj)
                fprintf(trajFid, '%d,%.4f,%.2f,%.2f\n', ...
                        [attempt * ones(1, size(traj, 1)); traj']);
            end

            % ESC was pressed during this trial: it is now logged, so abort
            if abortNow
                error('Experiment:abort', 'Experiment aborted by user (ESC key).');
            end

            % ---- Wait until the mouse goes back to the starting position ----
            [~, ~, boundsText] = DrawFormattedText(win, 'Torna a la caixa', 'center', screenYpix*0.2, [255 255 255]);
            Screen('Flip', win, 0, 1)

            [x, y] = GetMouse(win);
            while max(abs(x - startPos(1)), abs(y - startPos(2))) > cfg.startBoxSize
                CheckEscape();
                [x, y] = GetMouse(win);
            end

            padding = 10;
            coveredText = InsetRect(boundsText, -padding, -padding);
            Screen('FillRect', win, cfg.bgColor, coveredText)
            Screen('Flip', win, 0, 1)

            preloaded = false;
        end
    end

    %% ---- End screen ----
    Screen('Flip', win)
    DrawFormattedText(win, 'Thank you! The experiment is complete.', ...
                       'center', 'center', cfg.textColor);
    Screen('Flip', win);
    WaitSecs(2);

    %% ---- Save data ----
    fclose(trajFid);      % close the trajectory CSV so everything is flushed to disk
    trajFid = -1;

    SaveData(results, allTrajectories, cfg, outPath, matPath);

    fprintf('Trial data saved to: %s\n', outPath);
    fprintf('Trajectories saved to: %s and %s\n', trajCsvFile, matPath);

    %% ---- Cleanup ----
    ListenChar(0);
    PsychPortAudio('Close', pahandle);
    PsychPortAudio('Close', pamaster);
    sca;

catch err
    % Runs on ESC and on any error: clean up, then save whatever is available
    ListenChar(0);
    if trajFid ~= -1
        fclose(trajFid);      % flushes the trajectory CSV written so far
        trajFid = -1;
    end
    try PsychPortAudio('Close'); end
    sca;

    try
        SaveData(results, allTrajectories, cfg, outPath, matPath);
        fprintf('Partial data saved to: %s\n', outPath);
        fprintf('Trajectories saved to: %s and %s\n', trajCsvFile, matPath);
    catch saveErr
        warning('Could not save partial data: %s', saveErr.message);
    end

    if strcmp(err.identifier, 'Experiment:abort')
        fprintf('Experiment aborted by user (ESC key).\n');
    else
        rethrow(err);
    end
end

%% ================= LOCAL FUNCTIONS =================

function SaveData(results, allTrajectories, cfg, outPath, matPath)
    % Writes trial-level CSV (if there is any data) and the trajectories .mat
    if ~isempty(results)
        writetable(struct2table(results), outPath);
    end
    % drop the unused preallocated cells at the end
    last = find(~cellfun(@isempty, allTrajectories), 1, 'last');
    allTrajectories = allTrajectories(1:last);   % 1:[] gives an empty cell array
    save(matPath, 'allTrajectories', 'cfg');
end

function click = GenerateClick(fs, dur, freq)
    % Brief windowed tone pip used as a single "click"
    nsamples_dur = round(dur*fs);

    [audio_samples, fs_file] = audioread("clic.wav");
    audio_samples = audio_samples';
    length_clic = length(audio_samples);

    samples_clic_dur = round(length_clic/2-nsamples_dur/2);
    click = audio_samples(1, samples_clic_dur : samples_clic_dur + nsamples_dur - 1);

end

function [seq, correctSide] = generateTrial(delta, clickTotal, nFirst)
    % Builds the click sequence of one trial (1 = left ear, 2 = right ear).
    %   - Clicks 1..nFirst: each assigned randomly and independently to L or R
    %     (both can fall in the same ear). They do NOT affect the correct side.
    %   - Remaining clicks (nRem = clickTotal - nFirst): split so that
    %     (#left - #right) = delta, in random order.
    %       delta = +nRem -> all left ... 0 -> half/half ... -nRem -> all right
    %   - correctSide is determined by the remaining clicks only:
    %     delta > 0 -> left (1), delta < 0 -> right (2), delta == 0 -> random.
    nRem     = clickTotal - nFirst;
    nLeftRem = (nRem + delta) / 2;
    assert(nLeftRem == round(nLeftRem) && nLeftRem >= 0 && nLeftRem <= nRem, ...
           'delta must have the same parity as %d and lie between -%d and %d', nRem, nRem, nRem);

    rem = [1*ones(1, nLeftRem) 2*ones(1, nRem - nLeftRem)];
    rem = rem(randperm(nRem));

    first = randi(2, 1, nFirst);
    seq   = [first rem];

    if delta > 0
        correctSide = 1;
    elseif delta < 0
        correctSide = 2;
    else
        correctSide = randi(2);
    end
end

function stereo = BuildInterleavedClickTrain(seq, rate, dur, freq, fs)
    % Builds a 2 x nSamples stereo buffer containing a SINGLE click
    % stream at a constant rate of `rate` clicks/second (one click event
    % every 1/rate seconds), with each individual click routed entirely
    % to the left or right channel, following seq (1 = left, 2 = right).
    click = GenerateClick(fs, dur, freq);
    isi = 1 / rate;

    totalClicks = numel(seq);

    nSamplesTotal = round((totalClicks - 1) * isi * fs) + length(click) + 1;
    stereo = zeros(2, nSamplesTotal);
    for k = 1:totalClicks
        startIdx = round((k - 1) * isi * fs) + 1;
        ch = seq(k);
        stereo(ch, startIdx:startIdx + length(click) - 1) = ...
            stereo(ch, startIdx:startIdx + length(click) - 1) + click;
    end
end

function WaitForSpecificKey(keyName)
    % Blocks until the named key is pressed (ignores all other keys)
    targetCode = KbName(keyName);
    while true
        CheckEscape();
        [keyIsDown, ~, keyCode] = KbCheck(-1);
        if keyIsDown && keyCode(targetCode)
            while KbCheck(-1); end % wait for release
            break;
        end
    end
end

function [respSide, MT, traj, status] = TrackReach(win, posLeft, posRight, radius, ...
                                                   trainDurSec, pahandle, cfg)
    % Starts the audio and samples the mouse at a fixed rate (cfg.mouseSampleDT)
    % from audio onset until a response circle is entered, the mouse stalls,
    % or trainDurSec + cfg.respTimeout seconds have elapsed. The mouse is
    % sampled WHILE the clicks are playing (no blocking wait).
    %
    % Returns:
    %   respSide - 1 (left circle), 2 (right circle), or NaN if no circle was reached
    %   MT       - seconds from audio onset to circle entry, or NaN
    %   traj     - Nx3 matrix [time_s, x_pix, y_pix]; time 0 = audio onset
    %   status   - 'ok'           a circle was reached
    %              'not finished' the mouse stalled (velocity criterion)
    %              'timeout'      no circle reached in time
    %              'aborted'      ESC was pressed during the reach

    respSide = NaN;
    MT       = NaN;
    status   = 'timeout';
    trialEnd = trainDurSec + cfg.respTimeout;

    traj = nan(ceil(trialEnd / cfg.mouseSampleDT) + 20, 3);   % preallocated
    n = 0;

    tResp   = PsychPortAudio('Start', pahandle, 1, 0, 1);     % t = 0 is audio onset
    tNext   = tResp;
    audioOn = true;

    while true
        t = GetSecs - tResp;
        if t > trialEnd
            break
        end

        % ESC pressed: stop here but still return the trajectory recorded so far
        if IsEscapePressed()
            status = 'aborted';
            break
        end

        % stop the audio once the click train is over (non-blocking)
        if audioOn && t >= trainDurSec
            PsychPortAudio('Stop', pahandle, 0);
            audioOn = false;
        end

        [mx, my] = GetMouse(win);
        n = n + 1;
        if n > size(traj, 1)
            traj = [traj; nan(100, 3)]; %#ok<AGROW>
        end
        traj(n, :) = [t, mx, my];

        if cfg.allowEarlyResponse || t >= trainDurSec

            if hypot(mx - posLeft(1), my - posLeft(2)) <= radius
                respSide = 1;
                MT = t;
                status = 'ok';
                break

            elseif hypot(mx - posRight(1), my - posRight(2)) <= radius
                respSide = 2;
                MT = t;
                status = 'ok';
                break
            end

        end


        if n >= cfg.velGraceSamples && mod(n, 10) == 0

            % Coordinates from the last 10 intervals
            recentXY = traj(n-10:n, 2:3);

            % Distance travelled between consecutive samples
            stepDistances = hypot(diff(recentXY(:,1)), ...
                                  diff(recentXY(:,2)));

            % Mean speed in pixels per sample
            meanVelocity = mean(stepDistances);

            if meanVelocity <= cfg.minVelocity
                status = 'not finished';
                break
            end

        end

        % fixed-rate sampling, scheduled against absolute time
        tNext = tNext + cfg.mouseSampleDT;
        WaitSecs('UntilTime', tNext);
    end

    if audioOn && strcmp(status, 'aborted')
        PsychPortAudio('Stop', pahandle, 0);   % response before the audio ended
    end

    traj = traj(1:n, :);
end

function tf = IsEscapePressed()
    % true if ESC is currently down on any keyboard
    persistent escCode
    if isempty(escCode); escCode = KbName('ESCAPE'); end
    [down, ~, keyCode] = KbCheck(-1);
    tf = down && keyCode(escCode);
end

function CheckEscape()
    % Throws a dedicated error if ESC is down; the catch block saves the data
    if IsEscapePressed()
        error('Experiment:abort', 'Experiment aborted by user (ESC key).');
    end
end

function escPressed = WaitSecsOrEsc(durSec)
    % Like WaitSecs, but returns true as soon as ESC is pressed
    tEnd = GetSecs + durSec;
    escPressed = false;
    while GetSecs < tEnd
        if IsEscapePressed()
            escPressed = true;
            return
        end
        WaitSecs(0.005);
    end
end

function label = SideLabel(sideCode)
    % Converts 1/2/NaN side codes to readable labels for the data file
    if isnan(sideCode)
        label = 'none';
    elseif sideCode == 1
        label = 'left';
    elseif sideCode == 2
        label = 'right';
    else
        label = 'invalid';
    end
end