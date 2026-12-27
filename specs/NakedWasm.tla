---- MODULE NakedWasm ----
EXTENDS Naturals

CONSTANTS Instances, FuelLimit, MemPages

VARIABLES fuel, memOwner, status

TypeOK ==
    /\ fuel \in [Instances -> 0..FuelLimit]
    /\ memOwner \in [Instances -> Instances]
    /\ status \in [Instances -> {"ready", "running", "trapped", "done"}]

Init ==
    /\ fuel = [i \in Instances |-> FuelLimit]
    /\ memOwner = [i \in Instances |-> i]
    /\ status = [i \in Instances |-> "ready"]

Step(i) ==
    /\ status[i] \in {"ready", "running"}
    /\ fuel[i] > 0
    /\ fuel' = [fuel EXCEPT ![i] = @ - 1]
    /\ status' = [status EXCEPT ![i] = IF @ = "ready" THEN "running" ELSE "running"]
    /\ UNCHANGED memOwner

TrapFuel(i) ==
    /\ fuel[i] = 0
    /\ status' = [status EXCEPT ![i] = "trapped"]
    /\ UNCHANGED <<fuel, memOwner>>

Next == \E i \in Instances : Step(i) \/ TrapFuel(i)

Spec == Init /\ [][Next]_<<fuel, memOwner, status>>

FuelBounded       == \A i \in Instances : fuel[i] <= FuelLimit
MemoryIsolation   == \A i, j \in Instances : (i /= j) => (memOwner[i] /= memOwner[j])
====
