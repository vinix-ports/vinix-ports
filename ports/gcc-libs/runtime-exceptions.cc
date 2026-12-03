#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

int main()
{
    bool caught = false;
    try {
        const std::vector<int> values{2, 3, 5};
        (void)values.at(values.size());
    } catch (const std::out_of_range& error) {
        caught = !std::string(error.what()).empty();
    }
    if (!caught)
        return 1;
    try {
        throw 42;
    } catch (int value) {
        if (value != 42)
            return 2;
        std::cout << "Vinix C++ shared-library and local exception handling passed\n";
        return 0;
    }
    return 3;
}
