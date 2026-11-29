#pragma once

#include "GameState.h"

namespace ll {

class BotAI {
public:
    static TurnCmd chooseCommand(const GameState& gs, int botPlayerId);
    static void solveWindCompensatedShot(const GameState& gs, const Entity& launcher, Vec2 targetPos,
                                         float noiseStd, XorShift64& rng, float& outAngleRad, float& outPower01,
                                         UnitType payloadType = UnitType::Shell);
};

} // namespace ll
