#pragma once
#include "Light.h"

// Mirrors `ROW` in Art/Shore/water.py: one line of water across a stream.
struct StreamRow {
    packed_float3 place;
    float speed;
    packed_float3 way;
    float width;
    float time;  // seconds since the water left the spring
    float white; // share of air in it
    float fall;  // 1 where it has left the rock
    float run;
    float lift[13]; // how far the bank raises it above its level
    float spare[3];
};

// Mirrors `SPLASH` in Art/Shore/water.py: where falling water lands.
struct Splash {
    packed_float3 place;
    float width;
    packed_float3 way;
    float power; // metres fallen, times the share of a full stream
};
