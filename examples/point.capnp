# -*- mode: capnp2 -*-
@0xa1b2c3d4e5f60718;

using Cxx = import "/capnp/c++.capnp";

annotation doc(struct, field) :Text;

const flag :Bool = true;
const big :Float32 = inf;
const pi :Float32 = 3.14159;

struct Point $doc("a 2D point") {
  x @0 :Float64;
  y @1 :Float64;
}

interface Readable {
  read @0 () -> (point :Point);
}

interface PointStore extends(Readable) {
  get @0 (id :UInt32) -> (point :Point);
}

struct Shape {
  area @0 :Float64;
  union {
    circle @1 :Float64;
    square @2 :Float64;
  }
}
