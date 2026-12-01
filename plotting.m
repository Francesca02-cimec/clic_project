%% PLOTTING
% --- load data ---

clear; clc;

folder = fullfile(pwd, 'results - auditory discrimination task');
[files, p] = uigetfile({'data_*.csv','Data files'}, ...
    'Select data .csv files (Ctrl/Shift to select several)', ...
    [folder filesep], 'MultiSelect', 'on');
if isequal(files, 0); return; end
files = cellstr(files);

resCell  = cell(1, numel(files));
trajCell = cell(1, numel(files));
offset   = 0;                        % trials already used by earlier participants

for i = 1:numel(files)
    f = files{i};                    % data_<subjID>_<yyyymmdd>_<HHMMSS>.csv

    trajFile = fullfile(p, ['trajectories_' f(6:end)]);
    if ~isfile(trajFile)
        warning('No trajectory file for %s - skipped.', f);
        continue
    end

    R = readtable(fullfile(p, f));
    T = readtable(trajFile);

    % continue trial numbering after the previous participant
    nTrials = max(R.trial);          % trials in this file, before removing invalid ones
    R.trial = R.trial + offset;
    R.subj  = repmat(i, height(R), 1);
    T.trial = T.trial + offset;
    offset  = offset + nTrials;

    % keep valid trials only
    keep = true(height(R), 1);
    invalid = true(height(R),1);
    if ismember('valid', R.Properties.VariableNames)
        keep = R.valid == 1;
        invalid = R.valid == 0;
    end
    invalidTrials = R.trial(invalid);
    Rinv = R(invalid,:);
    Tinv = T(ismember(T.trial, invalidTrials),:);

    validTrials = R.trial(keep);
    R = R(keep, :);
    T = T(ismember(T.trial, validTrials), :);
    
    resCell{i}  = R;
    trajCell{i} = T;
    res_invCell{i} = Rinv;
    traj_invCell{i} = Tinv;
end

results      = vertcat(resCell{:});
trajectories = vertcat(trajCell{:});
R_inv        = vertcat(res_invCell{:});
T_inv        = vertcat(traj_invCell{:});

fprintf('%d valid trials | %d trajectory samples\n', height(results), height(trajectories));

%% movement time against L-R
deltaLR = [results.L_minus_R];
MT   = [results.MT];
LR   = unique(deltaLR);
n_trials = length(results.trial);

m = zeros(1,length(LR));
st = zeros(1,length(LR));
sem = zeros(1, length(LR));

for i = 1:length(m)
    idx = deltaLR == LR(i);
    m(i) = mean(MT(idx), 'omitnan');
    st(i) = std(MT(idx),'omitnan');
    sem(i) = st(i)/sqrt(sum(idx));
end


figure
errorbar(LR, m, sem, 'o-', 'LineWidth', 1.5)
xlabel('Click difference (left - right)')
ylabel('Mean movement time (s)')
xlim([min(LR)-1, max(LR)+1])

%% movement time density plot
if istable(results)
    MT = results.MT(results.valid == 1);
else
    MT = [results.MT]';
    MT = MT([results.valid] == 1);
end
MT = MT(~isnan(MT));

[f, xi] = ksdensity(MT, 'Support', 'positive');   % movement time can't be negative
f = f(:)';  xi = xi(:)';

col = [0 0.45 0.85];
figure('Color', 'w'); hold on
fill([xi fliplr(xi)], [f zeros(size(f))], col, 'FaceAlpha', 0.25, 'EdgeColor', 'none');
plot(xi, f, 'Color', col, 'LineWidth', 2);
xline(mean(MT), 'k--', sprintf('mean = %.3f s', mean(MT)), 'LabelVerticalAlignment', 'bottom');
xlabel('Movement time (s)');
ylabel('Density');
title(sprintf('Movement time (n = %d trials)', numel(MT)));
box on

%% response likelihood against L-R
if istable(results)
    deltaLR  = results.L_minus_R;
    toLeft   = strcmp(results.response, 'left');
else
    deltaLR  = [results.L_minus_R]';
    toLeft   = strcmp({results.response}, 'left')';
end

LR   = unique(deltaLR);
pL   = nan(size(LR));
se   = nan(size(LR));

for i = 1:numel(LR)
    idx   = deltaLR == LR(i);
    n     = sum(idx);
    pL(i) = mean(toLeft(idx));
    se(i) = sqrt(pL(i) * (1 - pL(i)) / n);     % binomial SE
end

figure('Color', 'w'); hold on
errorbar(LR, pL, se, 'o-', 'LineWidth', 1.5, 'MarkerFaceColor', [0 0.45 0.85])
yline(0.5, 'k:');
xline(0, 'k:');
xlabel('Click difference (left - right)')
ylabel('P(choose left)')
xlim([min(LR)-1, max(LR)+1])
ylim([0 1])
box on

%% invalid trials against delta
delta = unique(R_inv.delta);
invalid_prop = zeros(1,length(delta));
all_invalid = length(R_inv.valid);

for k = 1:length(delta)
    idx = R_inv.delta == delta(k);
    invalid_prop(k) = length(R_inv.valid(idx))/ all_invalid;
end

figure
plot(delta, invalid_prop*100, '-o', 'LineWidth', 1.5, ...
    'MarkerSize', 6)

xlabel('\Delta')
ylabel('Contribution to all invalid trials (%)')
title('Distribution of invalid trials across \Delta')

ylim([0 100])
grid on
box off


%% trajectories 
screenW = 1920;  screenH = 1080;     % screen used in the experiment
startX  = screenW * 0.5;             % start box x -> 0

deltaLR = results.L_minus_R;
LR      = unique(deltaLR);
nPoints = 1000;
tq      = linspace(0, 1, nPoints);
allTraj = cell(1, numel(LR));

for i = 1:numel(LR)
    trials = results.trial(deltaLR == LR(i));
    T = nan(nPoints, 2, numel(trials));

    for k = 1:numel(trials)
        idx = trajectories.trial == trials(k);
        tt  = trajectories.time_s(idx);
        x   = trajectories.x_pix(idx) - startX;     % centered on the start box
        y   = trajectories.y_pix(idx);

        if numel(tt) < 2, continue, end
        [tt, u] = unique(tt);
        x = x(u);  y = y(u);
        if numel(tt) < 2, continue, end

        tn = (tt - tt(1)) / (tt(end) - tt(1));      % normalise time to 0-1
        T(:, 1, k) = interp1(tn, x, tq);
        T(:, 2, k) = interp1(tn, y, tq);
    end
    allTraj{i} = mean(T, 3, 'omitnan');
end

%% ---- Figure: average trajectories by click evidence ----
figure('Color', 'w', 'Units', 'centimeters', 'Position', [5 5 12 9]);
ax = axes; hold(ax, 'on');

% One colour per LR level (blue = negative, grey = 0, red = positive)
cNeg = [0.13 0.40 0.67];   cMid = [0.75 0.75 0.75];   cPos = [0.70 0.09 0.17];
cols = interp1([0 0.5 1], [cNeg; cMid; cPos], linspace(0, 1, numel(LR)));
% cols = parula(numel(LR));    % <- uncomment to use parula instead

% Reference shapes first, so the data lie on top
r = 50;  grey = [0.4 0.4 0.4];
rectangle('Position', [-0.25*screenW - r, 0.25*screenH - r, 2*r, 2*r], ...
          'Curvature', [1 1], 'EdgeColor', grey, 'LineWidth', 0.75);
rectangle('Position', [ 0.25*screenW - r, 0.25*screenH - r, 2*r, 2*r], ...
          'Curvature', [1 1], 'EdgeColor', grey, 'LineWidth', 0.75);
rectangle('Position', [-30, 0.9*screenH - 30, 60, 60], ...
          'EdgeColor', grey, 'LineWidth', 0.75);

% Mean trajectories
for i = 1:numel(LR)
    m = allTraj{i};
    plot(ax, m(:,1), m(:,2), 'Color', cols(i,:), 'LineWidth', 1.75);
end

% Axes
set(ax, 'YDir', 'reverse', 'FontName', 'Arial', 'FontSize', 9, ...
        'LineWidth', 0.75, 'TickDir', 'out', 'Box', 'off', 'Layer', 'top', ...
        'XTick', -500:250:500, 'YTick', 200:200:1000);
axis(ax, 'equal');
xlim(ax, [-560 560]);
ylim(ax, [200 1010]);
xlabel(ax, 'x position relative to start box (px)', 'FontSize', 10);
ylabel(ax, 'y position (px)', 'FontSize', 10);

% Colour bar made of discrete blocks (one per LR level)
colormap(ax, cols);
if numel(LR) > 1
    d = median(diff(LR));
    caxis(ax, [LR(1) - d/2, LR(end) + d/2]);   % centres each block on its LR value
else
    caxis(ax, [LR(1) - 1, LR(1) + 1]);
end
cb = colorbar(ax, 'eastoutside');
cb.Ticks         = LR;
cb.TickDirection = 'out';
cb.LineWidth     = 0.75;
cb.FontName      = 'Arial';
cb.FontSize      = 9;
cb.Label.String  = 'Click evidence (L - R)';
cb.Label.FontSize = 10;

% ---- Save ----
exportgraphics(gcf, 'avg_trajectories.pdf', 'ContentType', 'vector');
exportgraphics(gcf, 'avg_trajectories.png', 'Resolution', 600);

% figure; hold on
% cols = parula(numel(LR));
% for i = 1:numel(LR)
%     m = allTraj{i};
%     plot(m(:,1), m(:,2), 'Color', cols(i,:), 'LineWidth', 1.5, ...
%          'DisplayName', sprintf('LR = %g', LR(i)));
% end
% 
% % reference: response circles (radius 50 px) and start box (half-width 30 px)
% th = linspace(0, 2*pi, 100);  r = 50;
% plot(-0.25*screenW + r*cos(th), 0.25*screenH + r*sin(th), 'k', 'HandleVisibility', 'off')
% plot( 0.25*screenW + r*cos(th), 0.25*screenH + r*sin(th), 'k', 'HandleVisibility', 'off')
% rectangle('Position', [-30, 0.9*screenH - 30, 60, 60])
% 
% set(gca, 'YDir', 'reverse')
% xlabel('x position relative to start box (px)')
% ylabel('y position (px)')
% legend show
% axis equal

%% single-trial trajectories (random subset), y vs x only
nShow    = 10;                 % number of random trials to draw
lw       = 2.5;                % line width
useRng   = false;              % true -> same random trials every run
if useRng, rng(1); end

screenW = 1920;  screenH = 1080;
startX  = screenW * 0.5;

LR   = unique(results.L_minus_R);
cols = parula(numel(LR));
pick = results.trial(randperm(height(results), min(nShow, height(results))));

figure('Color', 'w', 'Units', 'centimeters', 'Position', [5 5 12 9]);
ax = axes; hold(ax, 'on');

% Reference shapes first, so the trials lie on top
r = 50;  grey = [0.4 0.4 0.4];
rectangle('Position', [-0.25*screenW - r, 0.75*screenH - r, 2*r, 2*r], ...
          'Curvature', [1 1], 'EdgeColor', grey, 'LineWidth', 0.75);
rectangle('Position', [ 0.25*screenW - r, 0.75*screenH - r, 2*r, 2*r], ...
          'Curvature', [1 1], 'EdgeColor', grey, 'LineWidth', 0.75);
rectangle('Position', [-30, 0.1*screenH - 30, 60, 60], ...
          'EdgeColor', grey, 'LineWidth', 0.75);

% Single trials
for k = 1:numel(pick)
    tr  = pick(k);
    idx = trajectories.trial == tr;
    x   = trajectories.x_pix(idx) - startX;      % centred on start box
    y   = screenH - trajectories.y_pix(idx);     % 0 at bottom of screen
    if numel(x) < 2, continue, end
    lr = results.L_minus_R(results.trial == tr);
    plot(ax, x, y, 'Color', cols(LR == lr, :), 'LineWidth', lw);
end

% Axes
set(ax, 'FontName', 'Arial', 'FontSize', 9, 'LineWidth', 0.75, ...
        'TickDir', 'out', 'Box', 'off', 'Layer', 'top', ...
        'XTick', -500:250:500, 'YTick', 0:200:800);
axis(ax, 'equal');
xlim(ax, [-560 560]);
ylim(ax, [0 880]);
xlabel(ax, 'x position relative to start box (px)', 'FontSize', 10);
ylabel(ax, 'y position from bottom of screen (px)', 'FontSize', 10);

% Colorbar (parula) instead of a per-trial legend
colormap(ax, cols);
if numel(LR) > 1
    d = median(diff(LR));
    caxis(ax, [LR(1) - d/2, LR(end) + d/2]);   % centres each colour band on its LR value
else
    caxis(ax, [LR(1) - 1, LR(1) + 1]);
end
cb = colorbar(ax, 'eastoutside');
cb.Ticks         = LR;
cb.TickDirection = 'out';
cb.LineWidth     = 0.75;
cb.FontName      = 'Arial';
cb.FontSize      = 9;
cb.Label.String  = 'Click evidence (L - R)';
cb.Label.FontSize = 10;

% ---- Save ----
exportgraphics(gcf, 'example_trials.pdf', 'ContentType', 'vector');
exportgraphics(gcf, 'example_trials.png', 'Resolution', 600);

% figure('Color', 'w'); hold on
% 
% for k = 1:numel(pick)
%     tr  = pick(k);
%     idx = trajectories.trial == tr;
%     x   = trajectories.x_pix(idx) - startX;      % centred on start box
%     y   = screenH - trajectories.y_pix(idx);     % flipped: 0 at bottom of screen
%     if numel(x) < 2, continue, end
% 
%     lr = results.L_minus_R(results.trial == tr);
%     plot(x, y, 'Color', cols(LR == lr, :), 'LineWidth', lw, ...
%          'DisplayName', sprintf('trial %d (LR = %g)', tr, lr));
% end
% 
% % reference: response circles (radius 50 px) and start box (half-width 30 px)
% th = linspace(0, 2*pi, 100);  r = 50;
% plot(-0.25*screenW + r*cos(th), 0.75*screenH + r*sin(th), 'k', 'HandleVisibility', 'off')
% plot( 0.25*screenW + r*cos(th), 0.75*screenH + r*sin(th), 'k', 'HandleVisibility', 'off')
% rectangle('Position', [-30, 0.1*screenH - 30, 60, 60])
% 
% axis equal
% xlabel('x position relative to start box (px)')
% ylabel('y position from bottom of screen (px)')
% legend show
% box on
%% performance improvement
% nBlocks = 5;
% 
% % valid trials only, in presentation order
% if istable(results)
%     acc = results.accuracy(results.valid == 1);
% else
%     acc = [results.accuracy]';
%     acc = acc([results.valid] == 1);
% end
% acc = acc(~isnan(acc));
% 
% n     = numel(acc);
% edges = round(linspace(0, n, nBlocks + 1));    % block boundaries, fine if n isn't divisible by nBlocks
% 
% m = nan(1, nBlocks);  sem = nan(1, nBlocks);
% for b = 1:nBlocks
%     a      = acc(edges(b)+1 : edges(b+1));
%     m(b)   = mean(a);
%     sem(b) = std(a) / sqrt(numel(a));
% end
% 
% blockEnd = edges(2:end);                       % valid trials completed at the end of each block
% 
% figure('Color', 'w'); hold on
% errorbar(blockEnd, m, sem, '-o', 'LineWidth', 1.5)
% yline(0.5, 'k:', 'chance');
% xlabel('Number of valid trials completed')
% ylabel('Accuracy')
% xlim([0, blockEnd(end) * 1.1])
% ylim([0 1])
% box on

%% performance improvement (per-participant block means -> mean and SEM across participants)
nBlocks = 5;

if istable(results)
    acc = results.accuracy;      valid = results.valid;      subj = results.subj;
else
    acc = [results.accuracy]';   valid = [results.valid]';   subj = [results.subj]';
end
ok   = valid == 1 & ~isnan(acc);
acc  = acc(ok);
subj = subj(ok);                 % rows are still in presentation order within each participant

subjIDs  = unique(subj);
nS       = numel(subjIDs);
accBlock = nan(nS, nBlocks);     % participants x blocks

for s = 1:nS
    a     = acc(subj == subjIDs(s));
    n     = numel(a);
    edges = round(linspace(0, n, nBlocks + 1));   % this participant's own block boundaries
    for b = 1:nBlocks
        accBlock(s, b) = mean(a(edges(b)+1 : edges(b+1)));
    end
end

m   = mean(accBlock, 1, 'omitnan');                                  % mean of participant means
sem = std(accBlock, 0, 1, 'omitnan') ./ sqrt(sum(~isnan(accBlock), 1));  % SEM across participants

figure('Color', 'w'); hold on
                                   % individual participants
errorbar(1:nBlocks, m, sem, '-o', 'LineWidth', 2, 'Color', [0 0.45 0.85], ...
         'MarkerFaceColor', [0 0.45 0.85], 'DisplayName', sprintf('Mean \\pm SEM (N = %d)', nS))
yline(0.5, 'k:', 'chance');
xlabel('Block')
ylabel('Accuracy')
xticks(1:nBlocks)
xlim([0.5 nBlocks + 0.5])
ylim([0 1])
legend('Location', 'southeast')
box on


%% x and y position against time
x_position = trajectories.x_pix;
y_position = trajectories.y_pix;
time = trajectories.time_s;
Ntrial = length(results.trial);
screenX      = 1920;             
screenY      = 1080; 


figure; hold on;
for i=1:Ntrial
    this_trial = trajectories.trial==i;    
plot(1:sum(this_trial), time(this_trial),'Color',[0 0 1 .3]);
end


figure; hold on;
for i=1:Ntrial
    this_trial = trajectories.trial==i;    
plot(time(this_trial), x_position(this_trial) - screenX*0.5,'Color',[0 0 1 .7]);
end

xlabel('time (ms)')
ylabel('x position')

figure; hold on;
for i=1:Ntrial
    this_trial = trajectories.trial==i;    
plot(time(this_trial), y_position(this_trial) - screenX*0.5,'Color',[0 0 1 .7]);
end

xlabel('time (ms)')
ylabel('y position')

figure; hold on;
for i=1:Ntrial
    this_trial = trajectories.trial==i;    
plot(x_position(this_trial), y_position(this_trial),'Color',[0 0 1 .3]);
end
xlabel('x position')
ylabel('y position')
set(gca,'YDir','reverse')

%% CONGRUENT AND INCONGRUENT 
%% ---- Settings ----
nPts         = 1000;              % points on the common time grid
ss           = get(0, 'ScreenSize'); 
% screenX      = 1920;          % screen width in px (CHANGE IF DIFFERENT)
% screenY      = 1080;               % screen height in px (CHANGE IF DIFFERENT)
circleXY     = [384 216];         % centre of the left response circle in screen px (x, y)
circleR      = 50;                % radius of the response circle in px
blueBase     = [0 0.45 0.85];     % congruent
orangeBase   = [0.95 0.5 0.05];   % incongruent
tieColor     = [0.55 0.55 0.55];
useValidOnly = true;
minTrials    = 1;                 % skip levels with fewer left-choice trials than this
timeMode     = 'real';            % 'real'       = seconds since trial start
                                  % 'normalised' = 0..1 of each trial's duration
tMaxPrctile  = 90;                % real mode: x-axis ends at this percentile of trial durations
                                  % (lower = less of the "parked at the circle" tail)

%% ---- Prepare data ----
% Expects: results      (table or struct array)
%          trajectories (table from the trajectories CSV)  OR
%          trajs / allTrajectories (cell array, one [time x y] matrix per trial number)
if istable(results), results = table2struct(results); end
trialNum = [results.trial];
if isfield(results, 'L_minus_R')
    LmR = [results.L_minus_R];                      % nLeft - nRight
else
    LmR = [results.deltaLR];
end

toLeft = strcmp({results.response}, 'left');        % only left choices
if useValidOnly
    ok = [results.valid] == 1 & toLeft;
else
    ok = toLeft;
end

if ~exist('trajs', 'var')
    if exist('allTrajectories', 'var')
        trajs = allTrajectories;
    else
        if ~istable(trajectories), trajectories = struct2table(trajectories); end
        trajs = cell(1, max(trialNum));
        for t = trialNum
            r = trajectories.trial == t;
            trajs{t} = [trajectories.time_s(r), trajectories.x_pix(r), trajectories.y_pix(r)];
        end
    end
end

levels = unique(LmR(ok));
levels = levels(:)';                                % row, so the loop gets one level at a time
maxLev = max(abs(levels));

%% ---- Trial durations and start position ----
firstX = nan(1, numel(trialNum));
dur    = nan(1, numel(trialNum));
for i = find(ok)
    T = trajs{trialNum(i)};
    if isempty(T) || size(T, 1) < 2, continue, end
    firstX(i) = T(1, 2);
    dur(i)    = T(end, 1) - T(1, 1);
end
x0 = median(firstX, 'omitnan');                     % median start x, used to place the circle

%% ---- Common time grid ----
switch timeMode
    case 'real'
        tMax  = prctile(dur(~isnan(dur)), tMaxPrctile);
        tGrid = linspace(0, tMax, nPts);
        xlab  = 'Time since trial start (s)';
    case 'normalised'
        tGrid = linspace(0, 1, nPts);
        xlab  = 'Normalised time (0 = start, 1 = end of movement)';
    otherwise
        error('timeMode must be ''real'' or ''normalised''.');
end

%% ---- Plot ----
figure('Color', 'w', 'Position', [100 100 1000 600]); hold on
yline(0, 'k--', 'LineWidth', 1.5);                              % trial start position
yline(circleXY(1) - x0, 'k:', 'LineWidth', 1);                  % circle centre (lateral)
yline(circleXY(1) - x0 + [-circleR circleR], '-', ...
      'Color', [0.6 0.6 0.6]);                                  % circle lateral edges

hLeg = []; legTxt = {};
for lev = levels
    idx = find(ok & LmR == lev);
    if numel(idx) < minTrials, continue, end

    w = 0.35 + 0.65 * abs(lev) / maxLev;
    if lev > 0
        col = blueBase * w + (1 - w);
        lab = 'Congruent';
    elseif lev < 0
        col = orangeBase * w + (1 - w);
        lab = 'Incongruent';
    else
        col = tieColor;
        lab = 'Tie';
    end

    M = nan(numel(idx), nPts);
    for k = 1:numel(idx)
        T = trajs{trialNum(idx(k))};
        if isempty(T) || size(T, 1) < 2, continue, end

        t  = T(:, 1) - T(1, 1);                     % time, 0 at trial start
        xx = T(:, 2) - T(1, 2);                     % lateral position, 0 at trial start

        % interp1 needs strictly increasing time points
        [t, u] = unique(t);
        xx = xx(u);
        if numel(t) < 2, continue, end

        if strcmp(timeMode, 'normalised')
            t = t / t(end);
        end

        % Hold the final position once the trial has ended, so the same set of
        % trials contributes to the mean at every time point (no drop-out steps).
        M(k, :) = interp1(t, xx, tGrid, 'linear', xx(end));
    end

    nUsed = nnz(~isnan(M(:, 1)));
    if nUsed == 0, continue, end

    my = mean(M, 1, 'omitnan');
    h = plot(tGrid, my, 'Color', col, 'LineWidth', 2.5);
    hLeg(end+1) = h; %#ok<SAGROW>
    legTxt{end+1} = sprintf('%s, L-R = %+d (n=%d)', lab, lev, nUsed); %#ok<SAGROW>
end

xlabel(xlab);
ylabel('Horizontal position relative to trajectory start (px)');
title('Left choices: mean horizontal position over time by click evidence (L - R clicks)');
legend(hLeg, legTxt, 'Location', 'eastoutside');
set(gca, 'YDir', 'reverse');                        % leftward movement plotted upwards, as before
xlim([0 tGrid(end)]);
box on

%% X AND Y VELOCITY DENSITY PLOTS
%% ---- Settings ----
dt           = 1/60;              % time step of the common time grid (s)
tMax         = 1.2;               % plot window in s; 0 = audio onset
smoothWin    = 5;                 % Gaussian smoothing window in samples (~80 ms at 60 Hz)
minN         = 5;                 % only plot time bins where at least this many trials contribute
flipBy       = 'response';        % 'response': x velocity positive towards the circle that was reached
                                  % 'evidence': x velocity positive towards the side with more clicks
                                  % 'none'    : raw x velocity, positive = rightward (left/right reaches cancel)
useValidOnly = true;

%% ---- Prepare data ----
% Expects: results      (table or struct array)
%          trajectories (table from the trajectories CSV)  OR
%          trajs / allTrajectories (cell array, one [time x y] matrix per trial number)
if istable(results), results = table2struct(results); end
trialNum = [results.trial];
nTr      = numel(results);

switch flipBy
    case 'response'
        sgn = 2*double(strcmp({results.response}, 'right')) - 1;      % right reach: +1, left reach: -1
    case 'evidence'
        sgn = 2*double(strcmp({results.correctSide}, 'right')) - 1;   % right evidence: +1, left evidence: -1
    otherwise
        sgn = ones(1, nTr);                                           % raw: positive = rightward
end

if useValidOnly
    ok = [results.valid] == 1;
else
    ok = true(1, nTr);
end

if ~exist('trajs', 'var')
    if exist('allTrajectories', 'var')
        trajs = allTrajectories;
    else
        if ~istable(trajectories), trajectories = struct2table(trajectories); end
        trajs = cell(1, max(trialNum));
        for t = trialNum
            r = trajectories.trial == t;
            trajs{t} = [trajectories.time_s(r), trajectories.x_pix(r), trajectories.y_pix(r)];
        end
    end
end

tGrid = 0:dt:tMax;
nT    = numel(tGrid);

if isfield(results, 'trainDur')
    tAudioEnd = mean([results.trainDur]);           % end of the click train (s from audio onset)
else
    tAudioEnd = NaN;
end

%% ---- Velocity of every trial on the common time grid ----
VX = nan(nTr, nT);
VY = nan(nTr, nT);
for i = find(ok)
    T = trajs{trialNum(i)};
    if isempty(T) || size(T, 1) < smoothWin + 2, continue, end

    [tt, u] = unique(T(:, 1));
    x = T(u, 2);
    y = T(u, 3);
    if numel(tt) < smoothWin + 2, continue, end

    % resample onto a regular time grid, smooth, then differentiate
    tg = (ceil(tt(1)/dt)*dt) : dt : tt(end);
    if numel(tg) < smoothWin + 2, continue, end
    xg = smoothdata(interp1(tt, x, tg), 'gaussian', smoothWin);
    yg = smoothdata(interp1(tt, y, tg), 'gaussian', smoothWin);

    vx = sgn(i) * gradient(xg, dt);                 % see flipBy for the sign convention
    vy = -gradient(yg, dt);                         % positive = up the screen

    ib = round(tg / dt) + 1;
    in = ib >= 1 & ib <= nT;
    VX(i, ib(in)) = vx(in);
    VY(i, ib(in)) = vy(in);
end

%% ---- Mean and SEM across all trials ----
nBin = sum(~isnan(VX), 1);                          % trials contributing to each time bin
good = nBin >= minN;

mvx = mean(VX, 1, 'omitnan');   svx = std(VX, 0, 1, 'omitnan') ./ sqrt(nBin);
mvy = mean(VY, 1, 'omitnan');   svy = std(VY, 0, 1, 'omitnan') ./ sqrt(nBin);
nUsed = nnz(any(~isnan(VX), 2));

%% ---- Plot ----
col = [0 0.45 0.85];

% ---- Figure 1: x velocity ----
figure('Color', 'w', 'Position', [100 100 900 400]);
axX = axes; hold on
fill([tGrid(good) fliplr(tGrid(good))], [mvx(good)+svx(good) fliplr(mvx(good)-svx(good))], ...
     col, 'FaceAlpha', 0.2, 'EdgeColor', 'none');
plot(tGrid(good), mvx(good), 'Color', col, 'LineWidth', 2.5);
yline(0, 'k:');
switch flipBy
    case 'response', ylab = 'x velocity towards reached circle (px/s)';
    case 'evidence', ylab = 'x velocity towards evidence side (px/s)';
    otherwise,       ylab = 'x velocity (px/s), + = right';
end
ylabel(ylab);
title(sprintf('Average x velocity across all trials (n = %d, mean \\pm SEM)', nUsed));
xlabel('Time from audio onset (s)');
box on
if ~isnan(tAudioEnd)
    xline(axX, tAudioEnd, 'k--', 'audio end', 'LabelVerticalAlignment', 'bottom');
end
xlim(axX, [0 tMax]);

% ---- Figure 2: y velocity ----
figure('Color', 'w', 'Position', [130 130 900 400]);
axY = axes; hold on
fill([tGrid(good) fliplr(tGrid(good))], [mvy(good)+svy(good) fliplr(mvy(good)-svy(good))], ...
     col, 'FaceAlpha', 0.2, 'EdgeColor', 'none');
plot(tGrid(good), mvy(good), 'Color', col, 'LineWidth', 2.5);
yline(0, 'k:');
ylabel('y velocity up the screen (px/s)');
xlabel('Time from audio onset (s)');
title(sprintf('Average y velocity across all trials (n = %d, mean \\pm SEM)', nUsed));
box on
if ~isnan(tAudioEnd)
    xline(axY, tAudioEnd, 'k--', 'audio end', 'LabelVerticalAlignment', 'bottom');
end
xlim(axY, [0 tMax]);