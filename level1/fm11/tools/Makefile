# C++ disk image tool of the FM-11 port (g++, standard library only)
CXX      ?= g++
CXXFLAGS ?= -std=c++17 -O2 -Wall -Wextra

all: mkdisk

mkdisk: mkdisk.cpp
	$(CXX) $(CXXFLAGS) -o $@ $<

clean:
	rm -f mkdisk

.PHONY: all clean
