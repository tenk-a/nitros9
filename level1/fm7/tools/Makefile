# C++ host tools of the FM-7 / FM77AV ports (g++, standard library only)
CXX      ?= g++
CXXFLAGS ?= -std=c++17 -O2 -Wall -Wextra
TOOLS = mkdisk mkkanjitest

all: $(TOOLS)

$(TOOLS): %: %.cpp
	$(CXX) $(CXXFLAGS) -o $@ $<

clean:
	rm -f $(TOOLS)

.PHONY: all clean
