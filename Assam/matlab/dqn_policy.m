function [action, margin] = dqn_policy(obs, tw, policy_mode)
%DQN_POLICY  The Objective 3 R13 benchmark candidate pooled_DQN_rall_s103_anen as a plain MLP (41 -> 128 -> 128 -> 2, ReLU).
%
% Stable-Baselines3 DQN: q = W3*relu(W2*relu(W1*obs + b1) + b2) + b3, deterministic action = argmax(q): 0 = BYPASS, 1 = ENABLE.
% No observation scaler (the schema has fixed physical scalings). Single precision, to mirror the float32 PyTorch policy.
% policy_mode 1 = B0 (always ENABLE, the controller Objective 3 RELEASED). margin = q(ENABLE) - q(BYPASS).
if policy_mode == 1
    action = 1; margin = 0; return;
end
x = single(obs(:));
z1 = max(single(tw.dqn.W1) * x + single(tw.dqn.b1), 0);
z2 = max(single(tw.dqn.W2) * z1 + single(tw.dqn.b2), 0);
q = single(tw.dqn.W3) * z2 + single(tw.dqn.b3);
action = double(q(2) > q(1));            % torch argmax returns the first index on a tie
margin = double(q(2) - q(1));
end
