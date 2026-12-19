export function choiceSessionSignature(own, deadline = 0) {
  return JSON.stringify({
    choices: (own?.choices || []).map(choice => choice.id),
    gold: own?.gold,
    level: own?.level,
    deadline,
  });
}
